defmodule Jack.Makemkvcon.RipManagerTest do
  use Jack.DataCase, async: false

  import Mox
  import Jack.AccountsFixtures

  alias Jack.Accounts.Scope
  alias Jack.Makemkvcon.RipManager

  setup :set_mox_global

  setup do
    RipManager.reset()
    user = user_fixture()
    scope = Scope.for_user(user)
    {:ok, scope: scope}
  end

  describe "get_jobs/0" do
    test "returns empty list when no jobs" do
      assert RipManager.get_jobs() == []
    end
  end

  describe "get_job/1" do
    test "returns nil for non-existent job" do
      assert RipManager.get_job("nonexistent") == nil
    end
  end

  describe "start_rip/5" do
    setup :verify_on_exit!

    test "creates a rip record and returns job_id", %{scope: scope} do
      stub(Jack.Makemkvcon.ExecutorMock, :rip, fn _drive, _titles, _output, _opts ->
        {:ok, "success output"}
      end)

      assert {:ok, job_id} =
               RipManager.start_rip(scope, 0, "Test Disc", [0, 1], "/tmp/test_output")

      assert is_binary(job_id)
      assert String.length(job_id) == 32

      wait_for_job_status(job_id, :completed)

      assert length(Jack.Media.list_rips(scope)) == 2
    end

    test "creates one persisted rip per selected title", %{scope: scope} do
      stub(Jack.Makemkvcon.ExecutorMock, :rip, fn _drive, _titles, output, _opts ->
        File.mkdir_p!(output)
        File.write!(Path.join(output, "title.mkv"), "test")
        {:ok, "success output"}
      end)

      assert {:ok, job_id} =
               RipManager.start_rip(scope, 0, "Test Disc", [0, 1], "/tmp/test_multi")

      wait_for_job_status(job_id, :completed)

      rips = Jack.Media.list_rips(scope)
      assert length(rips) == 2
      assert Enum.map(rips, & &1.title_index) |> Enum.sort() == [0, 1]
    end

    test "starts job with correct initial state", %{scope: scope} do
      stub(Jack.Makemkvcon.ExecutorMock, :rip, fn _drive, _titles, _output, _opts ->
        {:ok, "success"}
      end)

      {:ok, job_id} = RipManager.start_rip(scope, 0, "Test Disc", [0, 1], "/tmp/test_output")

      jobs = RipManager.get_jobs()
      job = Enum.find(jobs, fn j -> j.id == job_id end)

      assert job != nil
      assert job.disc_name == "Test Disc"
      assert job.drive_index == 0
      assert job.titles == [0, 1]
      assert job.output_path == "/tmp/test_output"
      assert job.status in [:starting, :ripping]

      wait_for_job_status(job_id, :completed)
    end

    test "broadcasts job update via PubSub", %{scope: scope} do
      RipManager.subscribe()

      stub(Jack.Makemkvcon.ExecutorMock, :rip, fn _drive, _titles, _output, _opts ->
        {:ok, "success"}
      end)

      {:ok, job_id} = RipManager.start_rip(scope, 0, "Test Disc", [0], "/tmp/test_output")

      assert_received {:rip_job_updated, job}
      assert job.disc_name == "Test Disc"
      assert job.status in [:starting, :ripping]

      wait_for_job_status(job_id, :completed)
    end

    test "persists error message on failure", %{scope: scope} do
      import ExUnit.CaptureLog

      stub(Jack.Makemkvcon.ExecutorMock, :rip, fn _drive, _titles, _output, _opts ->
        {:error, "makemkvcon error: disc not found"}
      end)

      capture_log(fn ->
        {:ok, job_id} = RipManager.start_rip(scope, 0, "Test Disc", [0], "/tmp/test_output")

        wait_for_job_status(job_id, :failed)

        job = RipManager.get_job(job_id)
        assert job.status == :failed
        assert job.error_message =~ "makemkvcon error"

        rip = Jack.Repo.get!(Jack.Media.Rip, job.rip_id)
        assert rip.status == :failed
        assert rip.error_message =~ "makemkvcon error"
      end)
    end

    test "persists media metadata when mkv output exists", %{scope: scope} do
      output_dir =
        Path.join(System.tmp_dir!(), "rip_manager_metadata_#{System.unique_integer([:positive])}")

      File.mkdir_p!(output_dir)
      File.write!(Path.join(output_dir, "movie.mkv"), "test")

      stub(Jack.Makemkvcon.ExecutorMock, :rip, fn _drive, _titles, _output, _opts ->
        {:ok, "success output"}
      end)

      {:ok, job_id} = RipManager.start_rip(scope, 0, "Test Disc", [0, 1], output_dir)

      wait_for_job_status(job_id, :completed)

      job = RipManager.get_job(job_id)
      rip = Jack.Repo.get!(Jack.Media.Rip, job.rip_id)

      assert rip.status == :completed
      assert rip.runtime_seconds != nil
      assert rip.finished_at != nil
      assert rip.started_at != nil
      assert rip.hdr in [true, false]
    end
  end

  describe "reset/0" do
    setup :verify_on_exit!

    test "clears all jobs", %{scope: scope} do
      stub(Jack.Makemkvcon.ExecutorMock, :rip, fn _drive, _titles, _output, _opts ->
        {:ok, "success"}
      end)

      {:ok, job_id} = RipManager.start_rip(scope, 0, "Disc 1", [0], "/tmp/output1")
      assert length(RipManager.get_jobs()) == 1

      wait_for_job_status(job_id, :completed)

      RipManager.reset()
      assert RipManager.get_jobs() == []
    end
  end

  describe "cancel_rip/1" do
    setup :verify_on_exit!

    test "cancels a running job", %{scope: scope} do
      parent = self()

      stub(Jack.Makemkvcon.ExecutorMock, :rip, fn _drive, _titles, _output, _opts ->
        send(parent, :rip_started)
        Process.sleep(1000)
        {:ok, "success"}
      end)

      {:ok, job_id} = RipManager.start_rip(scope, 0, "Test Disc", [0], "/tmp/test_output")

      assert_receive :rip_started, 1000

      assert :ok = RipManager.cancel_rip(job_id)

      job = RipManager.get_job(job_id)
      assert job.status == :cancelled

      rip = Jack.Repo.get!(Jack.Media.Rip, job.rip_id)
      assert rip.status == :cancelled
    end

    test "returns error for non-existent job" do
      assert {:error, :not_found} = RipManager.cancel_rip("nonexistent")
    end
  end

  describe "delete_rip/1" do
    setup :verify_on_exit!

    test "deletes a job and its files", %{scope: scope} do
      File.mkdir_p!("/tmp/test_delete_rip")

      stub(Jack.Makemkvcon.ExecutorMock, :rip, fn _drive, _titles, _output, _opts ->
        {:ok, "success"}
      end)

      {:ok, job_id} = RipManager.start_rip(scope, 0, "Test Disc", [0], "/tmp/test_delete_rip")

      wait_for_job_status(job_id, :completed)

      assert :ok = RipManager.delete_rip(job_id)
      assert RipManager.get_job(job_id) == nil
    end

    test "returns error for non-existent job" do
      assert {:error, :not_found} = RipManager.delete_rip("nonexistent")
    end
  end

  defp wait_for_job_status(job_id, expected_status, timeout \\ 1000) do
    start = System.monotonic_time(:millisecond)
    wait_loop(job_id, expected_status, start, timeout)
  end

  defp wait_loop(job_id, expected_status, start, timeout) do
    job = RipManager.get_job(job_id)

    cond do
      job && job.status == expected_status ->
        :ok

      job && job.status == :failed ->
        :ok

      System.monotonic_time(:millisecond) - start > timeout ->
        :ok

      true ->
        Process.sleep(10)
        wait_loop(job_id, expected_status, start, timeout)
    end
  end
end
