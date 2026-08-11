defmodule Jack.Ripper.StartupReconcilerTest do
  use Jack.DataCase, async: false

  alias Jack.Media
  alias Jack.Media.Ripping
  alias Jack.Ripper.StartupReconciler

  import Jack.AccountsFixtures, only: [user_scope_fixture: 0]
  import Jack.MediaFixtures

  test "requeues an interrupted rip when its current cycle has capacity" do
    scope = user_scope_fixture()
    rip = rip_fixture(scope)
    assert {:ok, attempt} = Ripping.begin_attempt(rip.id, "/tmp/rip-#{rip.id}/attempt-1")
    assert {:ok, _attempt} = Ripping.start_attempt(rip.id, attempt.id)

    assert :ok = StartupReconciler.reconcile()

    requeued = Media.get_rip!(scope, rip.id)
    assert requeued.status == :pending
    assert is_integer(requeued.active_job_id)
    assert [%{status: :interrupted}] = Ripping.list_attempts(rip.id)
  end

  test "finalizes a stale cancelling rip as cancelled" do
    scope = user_scope_fixture()
    rip = rip_fixture(scope, %{status: :cancelling})

    assert :ok = StartupReconciler.reconcile()
    assert Media.get_rip!(scope, rip.id).status == :cancelled
  end
end
