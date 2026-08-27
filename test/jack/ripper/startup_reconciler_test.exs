defmodule Jack.Ripper.StartupReconcilerTest do
  use Jack.DataCase, async: false

  import Mox

  alias Jack.Media
  alias Jack.Media.Rip
  alias Jack.Media.Ripping
  alias Jack.Ripper.RipWorker
  alias Jack.Ripper.StartupReconciler
  alias Jack.TestSupport.ApplicationEnv

  import Jack.AccountsFixtures, only: [user_scope_fixture: 0]
  import Jack.MediaFixtures

  setup do
    root = Path.join(System.tmp_dir!(), "jack-reconcile-#{System.unique_integer([:positive])}")
    File.mkdir_p!(root)

    ApplicationEnv.put(
      :jack,
      :rip,
      Keyword.put(Application.get_env(:jack, :rip, []), :staging_root, root)
    )

    on_exit(fn -> File.rm_rf(root) end)
    {:ok, root: root}
  end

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

  test "finalizes valid output left by an interrupted Rip", %{root: root} do
    expect(Jack.Ripper.CommandRunnerMock, :run, fn "ffprobe", _args, timeout: 30_000 ->
      {:ok, "codec_name=h264\nwidth=1920\nheight=1080\n", 0}
    end)

    scope = user_scope_fixture()
    rip = rip_fixture(scope)
    directory = Path.join([root, "rip-#{rip.id}", "attempt-1"])
    File.mkdir_p!(directory)
    File.write!(Path.join(directory, "movie.mkv"), "output")

    assert {:ok, attempt} = Ripping.begin_attempt(rip.id, directory)
    assert {:ok, _attempt} = Ripping.start_attempt(rip.id, attempt.id)

    assert :ok = StartupReconciler.reconcile()
    assert Media.get_rip!(scope, rip.id).status == :completed
    assert [%{status: :completed}] = Ripping.list_attempts(rip.id)
  end

  test "preserves an existing pending job during startup reconciliation" do
    scope = user_scope_fixture()
    rip = rip_fixture(scope)
    {:ok, job} = Oban.insert(RipWorker.new(%{rip_id: rip.id}))

    Repo.update!(Rip.lifecycle_changeset(rip, %{active_job_id: job.id}))
    assert :ok = StartupReconciler.reconcile()

    assert Media.get_rip!(scope, rip.id).active_job_id == job.id

    assert Repo.aggregate(
             from(oban_job in Oban.Job, where: oban_job.args["rip_id"] == ^rip.id),
             :count
           ) == 1
  end

  test "discards exhausted available jobs that would block the queue" do
    {:ok, job} = Oban.insert(RipWorker.new(%{rip_id: 999_999}))

    Repo.update_all(from(oban_job in Oban.Job, where: oban_job.id == ^job.id),
      set: [attempt: 1, state: "available"]
    )

    assert :ok = StartupReconciler.reconcile()
    assert Repo.get!(Oban.Job, job.id).state == "discarded"
  end

  test "cancels available jobs belonging to terminal Rips" do
    scope = user_scope_fixture()
    rip = rip_fixture(scope, %{status: :cancelled})
    {:ok, job} = Oban.insert(RipWorker.new(%{rip_id: rip.id}))

    assert :ok = StartupReconciler.reconcile()
    assert Repo.get!(Oban.Job, job.id).state == "cancelled"
  end
end
