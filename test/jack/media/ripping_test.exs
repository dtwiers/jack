defmodule Jack.Media.RippingTest do
  use Jack.DataCase, async: true

  alias Jack.Media
  alias Jack.Media.Ripping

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
    rip = rip_fixture(scope)

    assert {:ok, first_attempt} = Ripping.begin_attempt(rip.id, "/tmp/rip-#{rip.id}/attempt-1")
    assert first_attempt.attempt_number == 1
    assert {:ok, _} = Ripping.finish_attempt(rip.id, first_attempt.id, :failed, "Read error")
    assert {:ok, _rip} = Ripping.fail(rip.id, "Read error")
    assert {:ok, _rip} = Ripping.retry(rip.id)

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
end
