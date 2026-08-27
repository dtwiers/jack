defmodule Jack.Ripper.RipWorkerTest do
  use Jack.DataCase, async: false

  alias Jack.Media
  alias Jack.Media.Rip
  alias Jack.Media.Ripping
  alias Jack.Ripper.{CommandRunnerMock, MakeMKVDiscValidator, ProcessRunnerMock, RipWorker}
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

    scope = user_scope_fixture()
    rip = require_validation(create_and_enqueue_rip(scope))

    expect(Jack.Ripper.ProcessRunnerMock, :stream, fn on_port_open, args ->
      assert ["-r", "--messages=-stdout", "--progress=-stdout", "info", "disc:4"] == args
      on_port_open.(self())
      [{:line, "DRV:4,1,999,12,\"Example Drive\",\"Example Disc\",\"/dev/sr4\""}, {:exit, 0}]
    end)

    job = Oban.Job |> Jack.Repo.get!(rip.active_job_id)

    assert {:snooze, 300} = RipWorker.perform(job)

    assert %{
             status: :waiting_for_disc,
             current_task: "Waiting for expected disc: no disc detected"
           } =
             Media.get_rip!(scope, rip.id)
  end

  test "skips disc validation on the first attempt from the titles screen" do
    ApplicationEnv.put(:jack, :rip_disc_validator, MakeMKVDiscValidator)

    scope = user_scope_fixture()
    {:ok, rip} = Media.create_and_enqueue_rip(scope, selected_disc(), 4, selected_title())
    assert rip.skip_disc_validation == true

    # Exactly one MakeMKV invocation is expected: the rip itself. If disc
    # validation ran, a second (info) stream call would violate this count.
    expect(ProcessRunnerMock, :stream, 1, fn on_port_open, args ->
      assert "mkv" in args
      on_port_open.(self())
      File.write!(Path.join(List.last(args), "Example.mkv"), "output")
      [{:exit, 0}]
    end)

    expect(CommandRunnerMock, :run, fn "ffprobe", _args, timeout: 30_000 ->
      {:ok, "codec_name=h264\nwidth=1920\nheight=1080\n", 0}
    end)

    job = Oban.Job |> Jack.Repo.get!(rip.active_job_id)

    assert :ok = RipWorker.perform(job)

    completed = Media.get_rip!(scope, rip.id)
    assert completed.status == :completed
    assert completed.skip_disc_validation == false
  end

  test "rechecks a waiting Rip and creates its first attempt only after validation" do
    ApplicationEnv.put(:jack, :rip_disc_validator, MakeMKVDiscValidator)

    scope = user_scope_fixture()
    rip = require_validation(create_and_enqueue_rip(scope))

    expect(ProcessRunnerMock, :stream, 3, fn on_port_open, args ->
      if "mkv" in args do
        on_port_open.(self())
        File.write!(Path.join(List.last(args), "Example.mkv"), "output")
        [{:exit, 0}]
      else
        on_port_open.(self())

        case Process.get(:validation_calls, 0) do
          0 ->
            Process.put(:validation_calls, 1)
            [{:line, "DRV:4,1,999,0,\"Example Drive\",\"\",\"/dev/sr4\""}, {:exit, 0}]

          1 ->
            Process.put(:validation_calls, 2)
            validation_records() ++ [{:exit, 0}]
        end
      end
    end)

    expect(CommandRunnerMock, :run, fn "ffprobe", _args, timeout: 30_000 ->
      {:ok, "codec_name=h264\nwidth=1920\nheight=1080\n", 0}
    end)

    job = Oban.Job |> Jack.Repo.get!(rip.active_job_id)

    assert {:snooze, 300} = RipWorker.perform(job)
    assert Media.get_rip!(scope, rip.id).status == :waiting_for_disc
    assert Ripping.list_attempts(rip.id) == []

    assert :ok = RipWorker.perform(job)
    assert Media.get_rip!(scope, rip.id).status == :completed
    assert [%{attempt_number: 1}] = Ripping.list_attempts(rip.id)
  end

  test "fails when MakeMKV disc validation exits unsuccessfully" do
    ApplicationEnv.put(:jack, :rip_disc_validator, MakeMKVDiscValidator)

    scope = user_scope_fixture()
    rip = require_validation(create_and_enqueue_rip(scope))

    expect(Jack.Ripper.ProcessRunnerMock, :stream, fn _on_port_open, _args ->
      [{:exit, 127}]
    end)

    job = Oban.Job |> Jack.Repo.get!(rip.active_job_id)

    assert :ok = RipWorker.perform(job)

    assert %{
             status: :failed,
             error_message: "MakeMKV disc validation exited with status 127"
           } = Media.get_rip!(scope, rip.id)
  end

  test "finalizes valid output on retry without rereading the disc", %{root: root} do
    scope = user_scope_fixture()

    expect(ProcessRunnerMock, :stream, fn on_port_open, args ->
      output_directory = List.last(args)
      on_port_open.(self())
      File.write!(Path.join(output_directory, "Example.mkv"), "output")
      [{:exit, 0}]
    end)

    expect(CommandRunnerMock, :run, 2, fn "ffprobe", _args, timeout: 30_000 ->
      case Process.get(:ffprobe_attempts, 0) do
        0 ->
          Process.put(:ffprobe_attempts, 1)
          {:ok, "", 1}

        1 ->
          {:ok, "codec_name=h264\nwidth=1920\nheight=1080\n", 0}
      end
    end)

    {:ok, rip} = Media.create_and_enqueue_rip(scope, selected_disc(), 4, selected_title())
    job = Oban.Job |> Jack.Repo.get!(rip.active_job_id)
    attempt_directory = Path.join([root, "rip-#{rip.id}", "attempt-1"])

    assert {:snooze, 30} = RipWorker.perform(job)
    assert Media.get_rip!(scope, rip.id).status == :retrying

    assert :ok = RipWorker.perform(job)
    completed = Media.get_rip!(scope, rip.id)
    assert completed.status == :completed
    assert completed.file_path == Path.join(attempt_directory, "Example.mkv")
    assert [%{attempt_number: 1, status: :completed}] = Ripping.list_attempts(rip.id)
  end

  test "throttles progress persistence while MakeMKV streams rapidly" do
    parent = self()
    handler_id = {:rip_progress_query_counter, make_ref()}

    :ok =
      :telemetry.attach(
        handler_id,
        [:jack, :repo, :query],
        &__MODULE__.count_lock_query/4,
        parent
      )

    expect(ProcessRunnerMock, :stream, fn on_port_open, args ->
      on_port_open.(self())
      File.write!(Path.join(List.last(args), "Example.mkv"), "output")

      Enum.map(1..15, fn i -> {:line, "PRGV:#{i * 100},#{i * 100},1000"} end) ++ [{:exit, 0}]
    end)

    expect(CommandRunnerMock, :run, fn "ffprobe", _args, timeout: 30_000 ->
      {:ok, "codec_name=h264\nwidth=1920\nheight=1080\n", 0}
    end)

    scope = user_scope_fixture()
    {:ok, rip} = Media.create_and_enqueue_rip(scope, selected_disc(), 4, selected_title())
    job = Oban.Job |> Jack.Repo.get!(rip.active_job_id)

    try do
      assert :ok = RipWorker.perform(job)
    after
      :ok = :telemetry.detach(handler_id)
    end

    # 15 rapid progress messages must not each open a locked transaction.
    # Baseline locked reads come from claim, attempt begin/start, output
    # validation, and completion - roughly six - plus one throttled progress
    # attempt.
    lock_query_count = drain_lock_queries()
    assert lock_query_count in 1..8

    assert Media.get_rip!(scope, rip.id).status == :completed
  end

  def count_lock_query(_event, _measure, %{source: "rips", query: query}, parent) do
    if String.contains?(query, "FOR UPDATE"), do: send(parent, :rip_lock_query)
  end

  def count_lock_query(_event, _measure, _metadata, _parent), do: :ok

  defp drain_lock_queries(count \\ 0) do
    receive do
      :rip_lock_query -> drain_lock_queries(count + 1)
    after
      0 -> count
    end
  end

  defp isolate_master_status(_context) do
    MasterStatus.setup_isolated_master_status()
  end

  defp create_and_enqueue_rip(scope) do
    {:ok, rip} = Media.create_and_enqueue_rip(scope, selected_disc(), 4, selected_title())
    rip
  end

  # Validation-path tests must opt out of the titles-screen first-attempt skip.
  defp require_validation(rip) do
    Repo.update!(Rip.lifecycle_changeset(rip, %{skip_disc_validation: false}))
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

  defp validation_records do
    [
      {:line, "DRV:4,1,999,12,\"Example Drive\",\"Example Disc\",\"/dev/sr4\""},
      {:line, "CINFO:32,0,\"EXAMPLE\""},
      {:line, "TINFO:0,2,0,\"Main Feature\""},
      {:line, "TINFO:0,9,0,\"00:00:01\""},
      {:line, "TINFO:0,11,0,\"1\""},
      {:line, "TINFO:0,16,0,\"00000.m2ts\""},
      {:line, "TINFO:0,26,0,\"00000.m2ts\""}
    ]
  end
end
