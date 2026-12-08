defmodule Jack.MediaTest do
  use Jack.DataCase, async: true

  alias Jack.Media
  alias Jack.Media.Rip
  alias Jack.Media.Ripping
  alias Jack.Ripper.RipWorker

  import Jack.AccountsFixtures, only: [user_scope_fixture: 0]
  import Jack.MediaFixtures

  describe "shared Rips" do
    test "creates a Rip with durable snapshots and immutable attribution" do
      scope = user_scope_fixture()

      attrs = %{
        disc_name: "Example Disc",
        title_name: "Main Feature",
        drive_index: 2,
        title_index: 0,
        status: :pending,
        disc_fingerprint: "a" <> String.duplicate("b", 63),
        disc_snapshot: %{"type" => "blu_ray", "name" => "Example Disc", "volume" => "EXAMPLE"},
        title_snapshot: %{
          "index" => 0,
          "source_file" => "00000.m2ts",
          "size_bytes" => 1,
          "duration" => "00:00:01",
          "segment_map" => ["00000.m2ts"]
        }
      }

      assert {:ok, %Rip{} = rip} = Media.create_rip(scope, attrs)
      assert rip.created_by_user_id == scope.user.id
      assert rip.status == :pending
      assert rip.title_snapshot == attrs.title_snapshot
      assert is_nil(rip.submission_id)
    end

    test "submits sorted titles with one shared correlation id and job each" do
      scope = user_scope_fixture()
      disc = scanned_disc([scanned_title(2), scanned_title(0)])
      assert :ok = Media.subscribe_rips(scope)

      assert {:ok, [first, second]} = Media.create_rip_submission(scope, disc, 4, [2, 0, 2])

      assert [first.title_index, second.title_index] == [0, 2]
      assert first.submission_id == second.submission_id
      assert {:ok, _uuid} = Ecto.UUID.cast(first.submission_id)
      assert first.active_job_id
      assert second.active_job_id

      rip_ids = [first.id, second.id]
      assert Enum.count(Repo.all(Oban.Job), &(&1.args["rip_id"] in rip_ids)) == 2

      first_id = first.id
      second_id = second.id
      assert_receive {:created, [%Rip{id: ^first_id}, %Rip{id: ^second_id}]}
      refute_receive {:created, _rips}
    end

    test "one-title submissions also receive a correlation id" do
      scope = user_scope_fixture()
      disc = scanned_disc([scanned_title(2)])

      assert {:ok, [%Rip{submission_id: submission_id, title_index: 2}]} =
               Media.create_rip_submission(scope, disc, 1, [2])

      assert {:ok, _uuid} = Ecto.UUID.cast(submission_id)
    end

    test "a matching title conflict aborts the entire submission" do
      scope = user_scope_fixture()
      disc = scanned_disc([scanned_title(2), scanned_title(0)])
      assert {:ok, [title_zero, _title_two]} = Media.create_rip_submission(scope, disc, 1, [0, 2])
      assert :ok = Media.subscribe_rips(scope)
      before_count = Repo.aggregate(Rip, :count)
      before_job_count = Repo.aggregate(Oban.Job, :count)

      assert {:error, {:existing_rip, %Rip{id: conflict_id, title_index: 0}}} =
               Media.create_rip_submission(scope, disc, 3, [2, 0])

      assert conflict_id == title_zero.id
      assert Repo.aggregate(Rip, :count) == before_count
      assert Repo.aggregate(Oban.Job, :count) == before_job_count
      refute_receive {:created, _rips}
    end

    test "invalid and missing indexes reject all titles" do
      scope = user_scope_fixture()
      disc = scanned_disc([scanned_title(0), scanned_title(2)])
      before_count = Repo.aggregate(Rip, :count)
      before_job_count = Repo.aggregate(Oban.Job, :count)

      assert {:error, :invalid_selection} =
               Media.create_rip_submission(scope, disc, 1, [0, -1])

      assert {:error, :invalid_selection} =
               Media.create_rip_submission(scope, disc, 1, [0, 1])

      assert {:error, :invalid_selection} = Media.create_rip_submission(scope, disc, 1, [])
      assert Repo.aggregate(Rip, :count) == before_count
      assert Repo.aggregate(Oban.Job, :count) == before_job_count
    end

    test "a later title insert failure rolls back earlier titles and jobs" do
      scope = user_scope_fixture()
      disc = scanned_disc([scanned_title(0), scanned_title(2, 123)])
      assert :ok = Media.subscribe_rips(scope)
      before_count = Repo.aggregate(Rip, :count)
      before_job_count = Repo.aggregate(Oban.Job, :count)

      assert {:error, %Ecto.Changeset{}} = Media.create_rip_submission(scope, disc, 1, [0, 2])

      assert Repo.aggregate(Rip, :count) == before_count
      assert Repo.aggregate(Oban.Job, :count) == before_job_count
      refute_receive {:created, _rips}
    end

    test "conflict lookup keeps similar raw indexes distinct" do
      scope = user_scope_fixture()
      disc = scanned_disc([scanned_title(2), scanned_title(0)])
      assert {:ok, [zero, two]} = Media.create_rip_submission(scope, disc, 1, [0, 2])

      assert %{0 => %Rip{id: zero_id}, 2 => %Rip{id: two_id}} =
               Media.rip_conflicts_for_disc(scope, disc)

      assert zero_id == zero.id
      assert two_id == two.id
      assert zero.disc_fingerprint != two.disc_fingerprint
    end

    test "makes rips visible to every authenticated user" do
      creator_scope = user_scope_fixture()
      other_scope = user_scope_fixture()
      rip = rip_fixture(creator_scope)

      assert Media.get_rip!(other_scope, rip.id).id == rip.id
      assert Enum.any?(Media.list_rips(other_scope), &(&1.id == rip.id))
    end

    test "broadcasts committed updates on the global topic" do
      creator_scope = user_scope_fixture()
      other_scope = user_scope_fixture()
      assert :ok = Media.subscribe_rips(creator_scope)
      assert :ok = Media.subscribe_rips(other_scope)

      assert {:ok, rip} = Media.create_rip(creator_scope, fixture_attrs())
      rip_id = rip.id
      assert_receive {:created, %Rip{id: ^rip_id}}
    end

    test "allows another authenticated user to lock identity without changing attribution" do
      creator_scope = user_scope_fixture()
      other_scope = user_scope_fixture()
      rip = rip_fixture(creator_scope)

      assert {:ok, updated} =
               Media.lock_rip_identity(other_scope, rip, %{
                 source: :imdb,
                 source_id: "tt1234567",
                 media_kind: :movie,
                 metadata: %{}
               })

      assert updated.created_by_user_id == creator_scope.user.id
      assert updated.identity_source_id == "tt1234567"
    end

    test "rejects deletion while a Rip is active" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope)

      assert {:error, :active_rip} = Media.delete_rip(scope, rip)
      assert Media.get_rip!(scope, rip.id).id == rip.id
    end

    test "check again recreates a missing waiting job" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope, %{status: :waiting_for_disc, skip_disc_validation: true})

      assert {:ok, updated} = Media.check_rip_again(scope, rip)
      assert updated.status == :pending
      assert updated.skip_disc_validation == false
      assert is_integer(updated.active_job_id)
      assert Repo.get!(Oban.Job, updated.active_job_id).state == "available"
    end

    test "start reuses an existing active job" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope)
      {:ok, job} = Oban.insert(RipWorker.new(%{rip_id: rip.id}))
      rip = Repo.update!(Rip.lifecycle_changeset(rip, %{active_job_id: job.id}))

      assert {:ok, started} = Media.start_rip(scope, rip)
      assert started.active_job_id == job.id
      assert queued_job_count(rip.id) == 1
    end

    test "check again reuses an existing active job" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope, %{status: :waiting_for_disc})
      {:ok, job} = Oban.insert(RipWorker.new(%{rip_id: rip.id}))
      rip = Repo.update!(Rip.lifecycle_changeset(rip, %{active_job_id: job.id}))

      assert {:ok, checked} = Media.check_rip_again(scope, rip)
      assert checked.active_job_id == job.id
      assert queued_job_count(rip.id) == 1
    end

    test "check again wakes only waiting Rips with the same fingerprint" do
      scope = user_scope_fixture()
      other_scope = user_scope_fixture()
      fingerprint = "shared-waiting-fingerprint"

      first =
        rip_fixture(scope, %{status: :waiting_for_disc, disc_fingerprint: fingerprint})

      second =
        rip_fixture(other_scope, %{status: :waiting_for_disc, disc_fingerprint: fingerprint})

      unrelated =
        rip_fixture(scope, %{status: :waiting_for_disc, disc_fingerprint: "other-fingerprint"})

      {:ok, first_job} = Oban.insert(RipWorker.new(%{rip_id: first.id}))
      first = Repo.update!(Rip.lifecycle_changeset(first, %{active_job_id: first_job.id}))

      {:ok, scheduled_job} = Oban.insert(RipWorker.new(%{rip_id: second.id}))

      Repo.update_all(
        from(job in Oban.Job, where: job.id == ^scheduled_job.id),
        set: [
          state: "scheduled",
          scheduled_at: DateTime.add(DateTime.utc_now(:second), 3600, :second)
        ]
      )

      second =
        Repo.update!(Rip.lifecycle_changeset(second, %{active_job_id: scheduled_job.id}))

      assert :ok = Media.subscribe_rips(scope)
      assert {:ok, checked} = Media.check_rip_again(scope, first)

      assert checked.status == :pending
      assert checked.active_job_id == first_job.id
      assert Media.get_rip!(scope, second.id).status == :pending
      assert Media.get_rip!(scope, second.id).active_job_id == scheduled_job.id
      assert Media.get_rip!(scope, unrelated.id).status == :waiting_for_disc
      assert Repo.get!(Oban.Job, first_job.id).state == "available"
      assert Repo.get!(Oban.Job, scheduled_job.id).state == "available"
      assert queued_job_count(first.id) == 1
      assert queued_job_count(second.id) == 1
      assert queued_job_count(unrelated.id) == 0

      first_id = first.id
      second_id = second.id
      assert_receive {:updated, %Rip{id: ^first_id, status: :pending}}
      assert_receive {:updated, %Rip{id: ^second_id, status: :pending}}
    end

    test "lists all Rips in Basic queue order with derived positions" do
      scope = user_scope_fixture()
      now = DateTime.utc_now(:second)

      {running, running_job} =
        queue_rip_fixture(
          scope,
          %{status: :ripping},
          "executing",
          1,
          DateTime.add(now, -10, :second)
        )

      {available_later, _later_job} =
        queue_rip_fixture(scope, %{}, "available", 1, DateTime.add(now, -5, :second))

      {available_priority_first, _priority_job} =
        queue_rip_fixture(scope, %{}, "available", 0, now)

      {available_earlier, _earlier_job} =
        queue_rip_fixture(scope, %{}, "available", 1, DateTime.add(now, -20, :second))

      {scheduled, _scheduled_job} =
        queue_rip_fixture(scope, %{}, "scheduled", 2, DateTime.add(now, 60, :second))

      {retryable, _retryable_job} =
        queue_rip_fixture(scope, %{}, "retryable", 1, DateTime.add(now, 120, :second))

      no_live_job = rip_fixture(scope, %{status: :pending})
      terminal_older = rip_fixture(scope, %{status: :failed})
      terminal_newer = rip_fixture(scope, %{status: :completed})
      terminal_without_finish = rip_fixture(scope, %{status: :cancelled})

      Repo.update!(
        Rip.lifecycle_changeset(terminal_older, %{finished_at: DateTime.add(now, -120, :second)})
      )

      Repo.update!(
        Rip.lifecycle_changeset(terminal_newer, %{finished_at: DateTime.add(now, -60, :second)})
      )

      rows = Media.list_rips_for_queue(scope)

      assert Enum.map(rows, & &1.rip.id) == [
               running.id,
               available_priority_first.id,
               available_earlier.id,
               available_later.id,
               scheduled.id,
               retryable.id,
               no_live_job.id,
               terminal_newer.id,
               terminal_older.id,
               terminal_without_finish.id
             ]

      positions = Map.new(rows, &{&1.rip.id, &1.queue_label})
      assert positions[running.id] == "Running"
      assert positions[available_priority_first.id] == "Next"
      assert positions[available_earlier.id] == "Queued #2"
      assert positions[available_later.id] == "Queued #3"
      assert positions[scheduled.id] == "Queued #4"
      assert positions[retryable.id] == "Queued #5"
      assert is_nil(positions[no_live_job.id])
      assert is_nil(positions[terminal_newer.id])
      assert Enum.find(rows, &(&1.rip.id == running.id)).job.id == running_job.id
    end

    test "manual retry enters the available queue after existing work" do
      scope = user_scope_fixture()
      now = DateTime.utc_now(:second)

      {first, first_job} =
        queue_rip_fixture(scope, %{}, "available", 1, DateTime.add(now, -20, :second))

      {second, second_job} =
        queue_rip_fixture(scope, %{}, "available", 1, DateTime.add(now, -10, :second))

      failed = rip_fixture(scope, %{status: :failed})
      assert {:ok, retried} = Media.retry_rip(scope, failed)
      retry_job = Repo.get!(Oban.Job, retried.active_job_id)

      Repo.update_all(
        from(job in Oban.Job, where: job.id in ^[first_job.id, second_job.id]),
        set: [priority: retry_job.priority]
      )

      available_rips =
        Media.list_rips_for_queue(scope)
        |> Enum.filter(fn row -> match?(%Oban.Job{state: "available"}, row.job) end)
        |> Enum.map(& &1.rip.id)

      assert available_rips == [first.id, second.id, retried.id]
    end

    test "cancels only queued members from an exact submission" do
      scope = user_scope_fixture()
      disc = scanned_disc(Enum.map(0..5, &scanned_title/1))
      assert {:ok, rips} = Media.create_rip_submission(scope, disc, 4, Enum.to_list(0..5))

      [pending, waiting, retrying, validating, ripping, cancelling] =
        Enum.zip(rips, [
          :pending,
          :waiting_for_disc,
          :retrying,
          :validating_disc,
          :ripping,
          :cancelling
        ])
        |> Enum.map(fn {rip, status} ->
          Repo.update!(Rip.lifecycle_changeset(rip, %{status: status}))
        end)

      for {rip, state} <- [
            {pending, "available"},
            {waiting, "scheduled"},
            {retrying, "retryable"}
          ] do
        Repo.update_all(
          from(job in Oban.Job, where: job.id == ^rip.active_job_id),
          set: [state: state]
        )
      end

      {:ok, other_submission} =
        Media.create_and_enqueue_rip(scope, disc, 4, Map.fetch!(disc.titles, 0))

      other_submission =
        Repo.update!(Ecto.Changeset.change(other_submission, submission_id: Ecto.UUID.generate()))

      assert pending.disc_fingerprint == other_submission.disc_fingerprint
      assert pending.submission_id != other_submission.submission_id
      assert :ok = Media.subscribe_rips(scope)

      assert Enum.map(Media.list_submission_rips(scope, pending.submission_id), & &1.title_index) ==
               Enum.to_list(0..5)

      assert {:ok, %{cancelled: cancelled, untouched: untouched}} =
               Media.cancel_submission_remaining(scope, pending.submission_id)

      assert Enum.map(cancelled, & &1.title_index) == [0, 1, 2]
      assert Enum.map(untouched, & &1.title_index) == [3, 4, 5]

      for rip <- cancelled do
        assert Media.get_rip!(scope, rip.id).status == :cancelled
      end

      for rip <- Enum.take(rips, 3) do
        assert Repo.get!(Oban.Job, rip.active_job_id).state == "cancelled"
      end

      assert Media.get_rip!(scope, validating.id).status == :validating_disc
      assert Media.get_rip!(scope, ripping.id).status == :ripping
      assert Media.get_rip!(scope, cancelling.id).status == :cancelling
      assert Media.get_rip!(scope, other_submission.id).status == :pending

      for rip <- untouched do
        assert Repo.get!(Oban.Job, rip.active_job_id).state == "available"
      end

      for rip <- cancelled do
        rip_id = rip.id
        assert_receive {:updated, %Rip{id: ^rip_id, status: :cancelled}}
      end

      assert {:ok, %{cancelled: [], untouched: repeated}} =
               Media.cancel_submission_remaining(scope, pending.submission_id)

      assert Enum.map(repeated, & &1.title_index) == [0, 1, 2, 3, 4, 5]
      refute_receive {:updated, _rip}
    end

    test "rerip requires disc validation on the replacement Rip" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope, %{status: :completed})

      assert {:ok, rerip} = Media.rerip(scope, rip)
      assert rerip.skip_disc_validation == false
    end

    test "cancelling a queued Rip cancels its Oban job" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope)
      {:ok, job} = Oban.insert(RipWorker.new(%{rip_id: rip.id}))

      {:ok, rip} =
        rip
        |> Rip.lifecycle_changeset(%{active_job_id: job.id})
        |> Repo.update()

      assert {:ok, cancelled} = Media.cancel_rip(scope, rip)
      assert cancelled.status == :cancelled
      assert Repo.get!(Oban.Job, job.id).state == "cancelled"
    end

    test "does not delete a Rip using a stale terminal struct" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope, %{status: :completed})

      {:ok, _active} =
        rip
        |> Rip.lifecycle_changeset(%{status: :pending})
        |> Repo.update()

      assert {:error, :active_rip} = Media.delete_rip(scope, rip)
      assert Media.get_rip!(scope, rip.id).status == :pending
    end

    test "finishes cancellation immediately when no hardware operation remains" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope, %{status: :ripping})

      assert {:ok, cancelled} = Media.cancel_rip(scope, rip)
      assert cancelled.status == :cancelled
    end

    test "account deletion preserves shared Rip history and clears attribution" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope)
      user = Repo.get!(Jack.Accounts.User, scope.user.id)

      assert {:ok, _deleted_user} = Repo.delete(user)
      assert Media.get_rip!(scope, rip.id).created_by_user_id == nil
    end

    test "retry starts a fresh cycle with one job and preserves attempt history" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope)

      assert {:ok, attempt} = Ripping.begin_attempt(rip.id, "/tmp/rip-#{rip.id}/attempt-1")

      assert {:ok, _attempt} =
               Ripping.finish_attempt(rip.id, attempt.id, :failed, "MakeMKV exited with status 1")

      assert {:ok, failed} = Ripping.fail(rip.id, "MakeMKV exited with status 1")

      assert {:ok, retried} = Media.retry_rip(scope, failed)
      assert retried.status == :pending
      assert retried.cycle_number == 2
      assert retried.current_attempt == nil
      assert retried.error_message == nil
      assert retried.skip_disc_validation == false
      assert Repo.get!(Oban.Job, retried.active_job_id).state == "available"

      assert [%{attempt_number: 1, cycle_number: 1, status: :failed}] =
               Ripping.list_attempts(rip.id)

      assert queued_job_count(rip.id) == 1

      assert {:error, :not_retryable} = Media.retry_rip(scope, retried)
      assert queued_job_count(rip.id) == 1
      assert Media.get_rip!(scope, rip.id).status == :pending
    end

    test "retry rejects Rips that are not failed or cancelled" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope, %{status: :completed})

      assert {:error, :not_retryable} = Media.retry_rip(scope, rip)
      assert Media.get_rip!(scope, rip.id).status == :completed
      assert Repo.all(Oban.Job) == []
    end

    test "rerip copies locked identity and durable snapshots to the replacement" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope, %{status: :completed})

      assert {:ok, locked} =
               Media.lock_rip_identity(scope, rip, %{
                 source: :imdb,
                 source_id: "tt7654321",
                 media_kind: :movie,
                 metadata: %{"title" => "Example"}
               })

      assert {:ok, rerip} = Media.rerip(scope, locked)

      assert rerip.id != rip.id
      assert rerip.status == :pending
      assert rerip.created_by_user_id == scope.user.id
      assert rerip.disc_name == locked.disc_name
      assert rerip.disc_fingerprint == locked.disc_fingerprint
      assert rerip.disc_snapshot == locked.disc_snapshot
      assert rerip.title_snapshot == locked.title_snapshot
      assert rerip.identity_source == :imdb
      assert rerip.identity_source_id == "tt7654321"
      assert rerip.identity_media_kind == :movie
      assert rerip.identity_metadata == %{"title" => "Example"}
      assert rerip.identity_locked_at

      assert Media.get_rip!(scope, rip.id).status == :completed
    end

    test "rerip without a locked identity leaves the replacement unidentified" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope, %{status: :completed})

      assert {:ok, rerip} = Media.rerip(scope, rip)
      assert rerip.identity_locked_at == nil
      assert rerip.identity_source == nil
      assert rerip.identity_source_id == nil
    end

    test "a duplicate delivery cannot reclaim a claimed Rip" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope)
      {:ok, job} = Oban.insert(RipWorker.new(%{rip_id: rip.id}))
      rip = Repo.update!(Rip.lifecycle_changeset(rip, %{active_job_id: job.id}))

      assert {:ok, %Rip{status: :validating_disc}} = Ripping.claim(rip.id, job.id)

      assert :ok = RipWorker.perform(job)

      {:ok, duplicate_job} = Oban.insert(RipWorker.new(%{rip_id: rip.id}))
      assert {:error, :not_eligible} = Ripping.claim(rip.id, duplicate_job.id)

      assert Media.get_rip!(scope, rip.id).status == :validating_disc
      assert Ripping.list_attempts(rip.id) == []
    end
  end

  defp queue_rip_fixture(scope, attrs, state, priority, scheduled_at) do
    rip = rip_fixture(scope, attrs)
    {:ok, job} = Oban.insert(RipWorker.new(%{rip_id: rip.id}))

    Repo.update_all(
      from(queued_job in Oban.Job, where: queued_job.id == ^job.id),
      set: [state: state, priority: priority, scheduled_at: scheduled_at]
    )

    rip = Repo.update!(Rip.lifecycle_changeset(rip, %{active_job_id: job.id}))
    {rip, Repo.get!(Oban.Job, job.id)}
  end

  defp queued_job_count(rip_id) do
    Enum.count(Repo.all(Oban.Job), &(&1.args["rip_id"] == rip_id))
  end

  defp fixture_attrs do
    %{
      disc_name: "Example Disc",
      title_name: "Main Feature",
      drive_index: 2,
      title_index: 0,
      status: :pending,
      disc_fingerprint: "fixture-#{System.unique_integer([:positive])}",
      disc_snapshot: %{"type" => "blu_ray", "name" => "Example Disc", "volume" => "EXAMPLE"},
      title_snapshot: %{
        "index" => 0,
        "source_file" => "00000.m2ts",
        "size_bytes" => 1,
        "duration" => "00:00:01",
        "segment_map" => ["00000.m2ts"]
      }
    }
  end

  defp scanned_disc(titles) do
    %Jack.Ripper.State.Disc{
      disc_type: :blu_ray,
      name: "Scanned Disc",
      volume_name: "SCAN",
      titles: Map.new(titles, &{&1.index, &1})
    }
  end

  defp scanned_title(index, name \\ "Main Feature") do
    %Jack.Ripper.State.Title{
      index: index,
      name: name,
      duration: "00:10:00",
      size_bytes: 10,
      source_file: "00000.m2ts",
      segment_map: "00000.m2ts"
    }
  end
end
