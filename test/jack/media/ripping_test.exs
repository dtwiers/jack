defmodule Jack.Media.RippingTest do
  use Jack.DataCase, async: true

  alias Jack.Media
  alias Jack.Media.Rip
  alias Jack.Media.Ripping
  alias Jack.Ripper.RipWorker

  import Jack.AccountsFixtures, only: [user_scope_fixture: 0]
  import Jack.MediaFixtures

  test "Rips are global to authenticated users and retain creator attribution" do
    creator_scope = user_scope_fixture()
    other_scope = user_scope_fixture()
    rip = rip_fixture(creator_scope)

    assert [shared_rip] = Media.list_rips(other_scope)
    assert shared_rip.id == rip.id
    assert Media.get_rip!(other_scope, rip.id).created_by_user_id == creator_scope.user.id
  end

  test "attempt numbers increase across cycles" do
    scope = user_scope_fixture()
    rip = rip_fixture(scope, %{skip_disc_validation: true})

    assert {:ok, first_attempt} = Ripping.begin_attempt(rip.id, "/tmp/rip-#{rip.id}/attempt-1")
    assert first_attempt.attempt_number == 1
    assert {:ok, _} = Ripping.finish_attempt(rip.id, first_attempt.id, :failed, "Read error")
    assert {:ok, _rip} = Ripping.fail(rip.id, "Read error")
    assert {:ok, _rip} = Ripping.retry(rip.id)
    assert Media.get_rip!(scope, rip.id).skip_disc_validation == false

    assert {:ok, second_attempt} = Ripping.begin_attempt(rip.id, "/tmp/rip-#{rip.id}/attempt-2")
    assert second_attempt.attempt_number == 2
    assert second_attempt.cycle_number == 2
  end

  test "cancellation wins a terminal transition race" do
    scope = user_scope_fixture()
    rip = rip_fixture(scope, %{status: :ripping})

    assert {:ok, _rip} = Ripping.request_cancellation(rip.id)
    assert {:ok, cancelled} = Ripping.cancel(rip.id)
    assert cancelled.status == :cancelled
    assert {:error, :cancellation_requested} = Ripping.complete(rip.id, %{})
  end

  test "progress writes are throttled but task changes persist immediately" do
    scope = user_scope_fixture()
    rip = rip_fixture(scope, %{status: :ripping})
    now = DateTime.utc_now(:second)

    assert {:ok, persisted} =
             Ripping.record_progress(
               rip.id,
               %{current_progress_percent: 10, current_task: "Reading"},
               now
             )

    assert persisted.current_progress_percent == 10

    assert {:ok, unchanged} =
             Ripping.record_progress(
               rip.id,
               %{current_progress_percent: 11, current_task: "Reading"},
               now
             )

    assert unchanged.current_progress_percent == 10

    assert {:ok, task_changed} =
             Ripping.record_progress(
               rip.id,
               %{current_progress_percent: 11, current_task: "Writing"},
               now
             )

    assert task_changed.current_progress_percent == 11
    assert task_changed.current_task == "Writing"
  end

  test "a waiting Rip can be claimed again by its scheduled job" do
    scope = user_scope_fixture()
    rip = rip_fixture(scope, %{status: :waiting_for_disc})
    {:ok, job} = Oban.insert(RipWorker.new(%{rip_id: rip.id}))
    {:ok, _rip} = Ecto.Changeset.change(rip, active_job_id: job.id) |> Jack.Repo.update()

    assert {:ok, claimed} = Ripping.claim(rip.id, job.id)
    assert claimed.status == :validating_disc
  end

  test "a lower-level waiting check requires disc validation" do
    scope = user_scope_fixture()
    rip = rip_fixture(scope, %{status: :waiting_for_disc, skip_disc_validation: true})

    assert {:ok, checked} = Ripping.check_again(rip.id)
    assert checked.status == :pending
    assert checked.skip_disc_validation == false
  end

  test "only the first delivery can claim a Rip" do
    scope = user_scope_fixture()
    rip = rip_fixture(scope)
    {:ok, job} = Oban.insert(RipWorker.new(%{rip_id: rip.id}))

    rip =
      rip
      |> Rip.lifecycle_changeset(%{active_job_id: job.id})
      |> Repo.update!()

    assert {:ok, claimed} = Ripping.claim(rip.id, job.id)
    assert claimed.status == :validating_disc
    assert {:error, :not_eligible} = Ripping.claim(rip.id, job.id)
  end

  test "a cancellation request is not replaced by a generic failure" do
    scope = user_scope_fixture()
    rip = rip_fixture(scope, %{status: :ripping})

    assert {:ok, _rip} = Ripping.request_cancellation(rip.id)
    assert {:error, :cancellation_requested} = Ripping.fail(rip.id, "late failure")
    assert Media.get_rip!(scope, rip.id).status == :cancelling
  end

  test "auto retry and recovery requeue require disc validation" do
    scope = user_scope_fixture()
    rip = rip_fixture(scope, %{status: :ripping, skip_disc_validation: true})

    assert {:ok, retrying} = Ripping.retry_automatically(rip.id, "read error")
    assert retrying.skip_disc_validation == false

    assert {:ok, requeued} = Ripping.requeue_after_recovery(rip.id)
    assert requeued.skip_disc_validation == false
  end
end
