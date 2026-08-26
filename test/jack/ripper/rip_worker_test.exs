defmodule Jack.Ripper.RipWorkerTest do
  use Jack.DataCase, async: false

  alias Jack.Media
  alias Jack.Media.Ripping
  alias Jack.Ripper.{MakeMKVDiscValidator, RipWorker}
  alias Jack.TestSupport.{ApplicationEnv, MasterStatus}

  import Jack.AccountsFixtures, only: [user_scope_fixture: 0]
  import Mox

  setup :isolate_master_status
  setup :verify_on_exit!

  setup do
    root = Path.join(System.tmp_dir!(), "jack-rip-worker-#{System.unique_integer([:positive])}")
    File.mkdir_p!(root)

    ApplicationEnv.put(
      :jack,
      :rip,
      Keyword.put(Application.get_env(:jack, :rip, []), :staging_root, root)
    )

    ApplicationEnv.put(
      :jack,
      :rip_disc_validator,
      Jack.TestSupport.RipDiscValidator
    )

    ApplicationEnv.put(
      :jack,
      :ripper_process_runner,
      Jack.Ripper.ProcessRunnerMock
    )

    ApplicationEnv.put(
      :jack,
      :ripper_command_runner,
      Jack.Ripper.CommandRunnerMock
    )

    on_exit(fn -> File.rm_rf(root) end)
    {:ok, root: root}
  end

  test "completes a selected title after MakeMKV and ffprobe validate its output", %{root: root} do
    scope = user_scope_fixture()
    title = selected_title()
    disc = selected_disc()

    expect(Jack.Ripper.ProcessRunnerMock, :stream, fn on_port_open, args ->
      assert [
               "-r",
               "--messages=-stdout",
               "--progress=-stdout",
               "--noscan",
               "mkv",
               "disc:4",
               "0",
               output_directory
             ] = args

      on_port_open.(self())
      File.write!(Path.join(output_directory, "Example.mkv"), "not an empty file")
      [{:line, "PRGV:65536,65536,65536"}, {:exit, 0}]
    end)

    expect(Jack.Ripper.CommandRunnerMock, :run, fn "ffprobe", _args, timeout: 30_000 ->
      {:ok, "codec_name=h264\npix_fmt=yuv420p\nwidth=1920\nheight=1080\n", 0}
    end)

    assert {:ok, rip} = Media.create_and_enqueue_rip(scope, disc, 4, title)
    job = Oban.Job |> Jack.Repo.get!(rip.active_job_id)

    assert :ok = RipWorker.perform(job)

    completed = Media.get_rip!(scope, rip.id)
    assert completed.status == :completed
    assert completed.file_path == Path.join([root, "rip-#{rip.id}", "attempt-1", "Example.mkv"])
    assert completed.encoding == "h264"
    assert completed.resolution == "1920x1080"
    assert completed.current_progress_percent == nil
    assert [%{attempt_number: 1, status: :completed}] = Ripping.list_attempts(rip.id)
  end

  test "snoozes a missing-disc check for five minutes" do
    ApplicationEnv.put(:jack, :rip_disc_validator, MakeMKVDiscValidator)

    expect(Jack.Ripper.ProcessRunnerMock, :stream, fn on_port_open, args ->
      assert ["-r", "--messages=-stdout", "--progress=-stdout", "info", "disc:4"] == args
      on_port_open.(self())
      [{:line, "DRV:4,1,999,12,\"Example Drive\",\"Example Disc\",\"/dev/sr4\""}, {:exit, 0}]
    end)

    scope = user_scope_fixture()
    {:ok, rip} = Media.create_and_enqueue_rip(scope, selected_disc(), 4, selected_title())
    job = Oban.Job |> Jack.Repo.get!(rip.active_job_id)

    assert {:snooze, 300} = RipWorker.perform(job)

    assert %{
             status: :waiting_for_disc,
             current_task: "Waiting for expected disc: no disc detected"
           } =
             Media.get_rip!(scope, rip.id)
  end

  test "fails when MakeMKV disc validation exits unsuccessfully" do
    ApplicationEnv.put(:jack, :rip_disc_validator, MakeMKVDiscValidator)

    expect(Jack.Ripper.ProcessRunnerMock, :stream, fn _on_port_open, _args ->
      [{:exit, 127}]
    end)

    scope = user_scope_fixture()
    {:ok, rip} = Media.create_and_enqueue_rip(scope, selected_disc(), 4, selected_title())
    job = Oban.Job |> Jack.Repo.get!(rip.active_job_id)

    assert :ok = RipWorker.perform(job)

    assert %{
             status: :failed,
             error_message: "MakeMKV disc validation exited with status 127"
           } = Media.get_rip!(scope, rip.id)
  end

  defp isolate_master_status(_context) do
    MasterStatus.setup_isolated_master_status()
  end

  defp selected_disc do
    %Jack.Ripper.State.Disc{
      disc_type: :blu_ray,
      name: "Example Disc",
      volume_name: "EXAMPLE"
    }
  end

  defp selected_title do
    %Jack.Ripper.State.Title{
      index: 0,
      name: "Main Feature",
      source_file: "00000.m2ts",
      size_bytes: 1,
      duration: "00:00:01",
      segment_map: "00000.m2ts"
    }
  end
end
