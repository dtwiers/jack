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
end
