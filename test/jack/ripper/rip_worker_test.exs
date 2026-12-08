defmodule Jack.Ripper.RipWorkerTest do
  use Jack.DataCase, async: false

  alias Ecto.Adapters.SQL.Sandbox
  alias Jack.Media
  alias Jack.Media.Rip
  alias Jack.Media.Ripping
  alias Jack.Ripper.CommandRunnerMock
  alias Jack.Ripper.MakeMKVDiscValidator
  alias Jack.Ripper.Parser.Messages.DriveScanMessage
  alias Jack.Ripper.ProcessRunnerMock
  alias Jack.Ripper.RipWorker
  alias Jack.Ripper.Staging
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
      Application.get_env(:jack, :rip, [])
      |> Keyword.put(:staging_root, root)
      |> Keyword.put(:automatic_retry_ms, 1)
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

    Jack.MasterStatus.ripper_log_message(%DriveScanMessage{
      index: 4,
      status: :closed,
      flags: 12,
      disc_type: :blu_ray,
      device_name: "/dev/sr4",
      drive_name: "Example Drive",
      disc_name: "Example Disc"
    })

    Jack.MasterStatus.get_state()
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

  test "uses the chosen base filename when the rip finishes", %{root: root} do
    scope = user_scope_fixture()

    expect(ProcessRunnerMock, :stream, fn on_port_open, args ->
      output_directory = List.last(args)
      on_port_open.(self())
      File.write!(Path.join(output_directory, "MakeMKV Title.mkv"), "output")
      [{:exit, 0}]
    end)

    expect(CommandRunnerMock, :run, fn "ffprobe", _args, timeout: 30_000 ->
      {:ok, "codec_name=h264\nwidth=1920\nheight=1080\n", 0}
    end)

    {:ok, rip} = Media.create_and_enqueue_rip(scope, selected_disc(), 4, selected_title())

    assert {:ok, _rip} = Media.set_desired_filename(scope, rip, "Chosen Name")

    assert :ok = RipWorker.perform(Jack.Repo.get!(Oban.Job, rip.active_job_id))

    completed = Media.get_rip!(scope, rip.id)
    expected_path = Path.join([root, "rip-#{rip.id}", "attempt-1", "Chosen Name.mkv"])

    assert completed.file_path == expected_path
    assert File.read!(expected_path) == "output"
    refute File.exists?(Path.join([root, "rip-#{rip.id}", "attempt-1", "MakeMKV Title.mkv"]))
  end

  test "renames completed output when identity is assigned afterward", %{root: root} do
    scope = user_scope_fixture()
    {:ok, rip} = Media.create_and_enqueue_rip(scope, selected_disc(), 4, selected_title())
    {:ok, attempt_directory} = Staging.prepare_attempt(rip.id, 1)
    original_path = Path.join(attempt_directory, "MakeMKV Title.mkv")
    File.write!(original_path, "output")

    completed =
      Jack.Repo.update!(
        Rip.lifecycle_changeset(rip, %{
          status: :completed,
          output_path: attempt_directory,
          file_path: original_path,
          finished_at: DateTime.utc_now(:second)
        })
      )

    assert {:ok, updated} =
             Media.set_desired_filename(scope, completed, "Chosen Name")

    expected_path = Path.join([root, "rip-#{rip.id}", "attempt-1", "Chosen Name.mkv"])

    assert updated.file_path == expected_path
    assert File.read!(expected_path) == "output"
    refute File.exists?(original_path)
  end

  test "duplicate worker delivery does not invoke MakeMKV twice" do
    scope = user_scope_fixture()

    expect(ProcessRunnerMock, :stream, 1, fn on_port_open, args ->
      assert "mkv" in args
      on_port_open.(self())
      File.write!(Path.join(List.last(args), "Example.mkv"), "output")
      [{:exit, 0}]
    end)

    expect(CommandRunnerMock, :run, fn "ffprobe", _args, timeout: 30_000 ->
      {:ok, "codec_name=h264\nwidth=1920\nheight=1080\n", 0}
    end)

    {:ok, rip} = Media.create_and_enqueue_rip(scope, selected_disc(), 4, selected_title())
    job = Oban.Job |> Jack.Repo.get!(rip.active_job_id)

    assert :ok = RipWorker.perform(job)
    assert :ok = RipWorker.perform(job)
    assert Media.get_rip!(scope, rip.id).status == :completed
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

  test "validates the disc before an automatic retry" do
    ApplicationEnv.put(:jack, :rip_disc_validator, MakeMKVDiscValidator)

    scope = user_scope_fixture()

    expect(ProcessRunnerMock, :stream, 3, fn on_port_open, args ->
      cond do
        "mkv" in args and Process.get(:retry_mkv_calls, 0) == 0 ->
          Process.put(:retry_mkv_calls, 1)
          on_port_open.(self())
          [{:exit, 1}]

        "info" in args ->
          on_port_open.(self())
          validation_records() ++ [{:exit, 0}]

        "mkv" in args ->
          on_port_open.(self())
          File.write!(Path.join(List.last(args), "Example.mkv"), "output")
          [{:exit, 0}]
      end
    end)

    expect(CommandRunnerMock, :run, fn "ffprobe", _args, timeout: 30_000 ->
      {:ok, "codec_name=h264\nwidth=1920\nheight=1080\n", 0}
    end)

    {:ok, rip} = Media.create_and_enqueue_rip(scope, selected_disc(), 4, selected_title())
    job = Oban.Job |> Jack.Repo.get!(rip.active_job_id)

    assert :ok = RipWorker.perform(job)
    assert Media.get_rip!(scope, rip.id).skip_disc_validation == false
    assert Media.get_rip!(scope, rip.id).status == :completed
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

  test "finalizes valid output on retry and applies the latest filename", %{root: root} do
    scope = user_scope_fixture()
    {:ok, rip} = Media.create_and_enqueue_rip(scope, selected_disc(), 4, selected_title())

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

          assert {:ok, _rip} =
                   Media.set_desired_filename(
                     scope,
                     Media.get_rip!(scope, rip.id),
                     "Recovered Name"
                   )

          {:ok, "", 1}

        1 ->
          {:ok, "codec_name=h264\nwidth=1920\nheight=1080\n", 0}
      end
    end)

    job = Oban.Job |> Jack.Repo.get!(rip.active_job_id)
    attempt_directory = Path.join([root, "rip-#{rip.id}", "attempt-1"])

    assert :ok = RipWorker.perform(job)

    completed = Media.get_rip!(scope, rip.id)
    expected_path = Path.join(attempt_directory, "Recovered Name.mkv")

    assert completed.status == :completed
    assert completed.file_path == expected_path
    assert File.read!(expected_path) == "output"
    refute File.exists?(Path.join(attempt_directory, "Example.mkv"))
    assert [%{attempt_number: 1, status: :completed}] = Ripping.list_attempts(rip.id)
  end

  test "fails the Rip when a second nonzero MakeMKV exit exhausts the cycle" do
    scope = user_scope_fixture()

    expect(ProcessRunnerMock, :stream, 2, fn on_port_open, args ->
      assert "mkv" in args
      on_port_open.(self())
      [{:exit, 1}]
    end)

    {:ok, rip} = Media.create_and_enqueue_rip(scope, selected_disc(), 4, selected_title())
    job = Oban.Job |> Jack.Repo.get!(rip.active_job_id)

    assert :ok = RipWorker.perform(job)

    failed = Media.get_rip!(scope, rip.id)
    assert failed.status == :failed
    assert failed.error_message == "MakeMKV exited with status 1"

    assert [
             %{attempt_number: 1, status: :failed, exit_code: 1},
             %{attempt_number: 2, status: :failed, exit_code: 1}
           ] = Ripping.list_attempts(rip.id)
  end

  test "retries a MakeMKV timeout once before failing the Rip" do
    scope = user_scope_fixture()

    expect(ProcessRunnerMock, :stream, 2, fn on_port_open, args ->
      assert "mkv" in args
      on_port_open.(self())
      [{:line, "PRGV:100,100,1000"}, {:timeout_exceeded, 300_000}, {:exit, 1}]
    end)

    {:ok, rip} = Media.create_and_enqueue_rip(scope, selected_disc(), 4, selected_title())
    job = Oban.Job |> Jack.Repo.get!(rip.active_job_id)

    assert :ok = RipWorker.perform(job)

    failed = Media.get_rip!(scope, rip.id)
    assert failed.status == :failed
    assert failed.error_message == "MakeMKV timed out"

    assert [
             %{attempt_number: 1, status: :failed, validation_result: :pending},
             %{attempt_number: 2, status: :failed, validation_result: :pending}
           ] = Ripping.list_attempts(rip.id)
  end

  test "fails immediately without retry when MakeMKV cannot start" do
    scope = user_scope_fixture()

    expect(ProcessRunnerMock, :stream, 1, fn _on_port_open, _args ->
      raise ErlangError, original: :enoent
    end)

    {:ok, rip} = Media.create_and_enqueue_rip(scope, selected_disc(), 4, selected_title())
    job = Oban.Job |> Jack.Repo.get!(rip.active_job_id)

    assert :ok = RipWorker.perform(job)

    failed = Media.get_rip!(scope, rip.id)
    assert failed.status == :failed
    assert failed.error_message == "MakeMKV could not start"
    assert [%{attempt_number: 1, status: :failed}] = Ripping.list_attempts(rip.id)
  end

  test "cancellation during MakeMKV wins the completion race" do
    parent = self()
    scope = user_scope_fixture()

    expect(ProcessRunnerMock, :stream, fn on_port_open, args ->
      assert "mkv" in args
      on_port_open.(self())
      send(parent, :rip_port_open)

      receive do
        {:ripper_cancelled, operation_id} ->
          send(parent, {:rip_cancelled, operation_id})
          [{:cancelled, :user_requested}]
      end
    end)

    {:ok, rip} = Media.create_and_enqueue_rip(scope, selected_disc(), 4, selected_title())
    job = Oban.Job |> Jack.Repo.get!(rip.active_job_id)
    rip_id = rip.id
    job_id = job.id

    worker =
      Task.async(fn ->
        receive do
          :start -> RipWorker.perform(job)
        end
      end)

    Mox.allow(ProcessRunnerMock, self(), worker.pid)
    Sandbox.allow(Jack.Repo, self(), worker.pid)
    send(worker.pid, :start)

    assert_receive :rip_port_open
    assert {:ok, _cancelling} = Media.cancel_rip(scope, rip)
    assert_receive {:rip_cancelled, {:rip, ^rip_id, ^job_id}}
    assert :ok = Task.await(worker)

    cancelled = Media.get_rip!(scope, rip.id)
    assert cancelled.status == :cancelled
    assert [%{attempt_number: 1, status: :cancelled}] = Ripping.list_attempts(rip.id)
  end

  test "cancellation during disc validation creates no attempt" do
    ApplicationEnv.put(:jack, :rip_disc_validator, MakeMKVDiscValidator)
    parent = self()
    scope = user_scope_fixture()

    expect(ProcessRunnerMock, :stream, fn on_port_open, args ->
      assert "info" in args
      on_port_open.(self())
      send(parent, :validation_port_open)

      receive do
        {:ripper_cancelled, _operation_id} ->
          [{:cancelled, :user_requested}]
      end
    end)

    rip = require_validation(create_and_enqueue_rip(scope))
    job = Oban.Job |> Jack.Repo.get!(rip.active_job_id)

    worker =
      Task.async(fn ->
        receive do
          :start -> RipWorker.perform(job)
        end
      end)

    Mox.allow(ProcessRunnerMock, self(), worker.pid)
    Sandbox.allow(Jack.Repo, self(), worker.pid)
    send(worker.pid, :start)

    assert_receive :validation_port_open
    assert {:ok, _cancelled} = Media.cancel_rip(scope, rip)
    assert :ok = Task.await(worker)

    cancelled = Media.get_rip!(scope, rip.id)
    assert cancelled.status == :cancelled
    assert Ripping.list_attempts(rip.id) == []
  end

  test "completes an automatic retry before the next Rip and releases optical lock" do
    ApplicationEnv.put(
      :jack,
      :rip,
      Keyword.put(Application.get_env(:jack, :rip, []), :automatic_retry_ms, 300)
    )

    scope = user_scope_fixture()
    {:ok, first} = Media.create_and_enqueue_rip(scope, selected_disc(), 4, selected_title(0))
    {:ok, second} = Media.create_and_enqueue_rip(scope, selected_disc(), 4, selected_title(2))
    first_job = Repo.get!(Oban.Job, first.active_job_id)
    second_job = Repo.get!(Oban.Job, second.active_job_id)
    parent = self()

    expect(ProcessRunnerMock, :stream, 3, fn on_port_open, args ->
      {rip_id, attempt_number} = attempt_identity(List.last(args))
      send(parent, {:attempt_started, rip_id, attempt_number})
      on_port_open.(self())

      if rip_id == first.id and attempt_number == 1 do
        [{:exit, 1}]
      else
        File.write!(Path.join(List.last(args), "Example.mkv"), "output")
        [{:exit, 0}]
      end
    end)

    expect(CommandRunnerMock, :run, 2, fn "ffprobe", _args, timeout: 30_000 ->
      {:ok, "codec_name=h264\nwidth=1920\nheight=1080\n", 0}
    end)

    assert :ok = Media.subscribe_rips(scope)

    worker =
      Task.async(fn ->
        receive do
          :start -> RipWorker.perform(first_job)
        end
      end)

    Mox.allow(ProcessRunnerMock, self(), worker.pid)
    Mox.allow(CommandRunnerMock, self(), worker.pid)
    Sandbox.allow(Jack.Repo, self(), worker.pid)
    send(worker.pid, :start)

    first_id = first.id
    assert_receive {:updated, %Rip{id: ^first_id, status: :retrying}}
    assert :ok = acquire_optical_lock(:retry_delay_probe)
    assert :ok = Jack.MasterStatus.release_optical_lock(:retry_delay_probe)

    assert :ok = Task.await(worker, 2_000)
    assert_receive {:attempt_started, ^first_id, 1}
    assert_receive {:attempt_started, ^first_id, 2}
    assert Media.get_rip!(scope, first.id).status == :completed

    assert :ok = RipWorker.perform(second_job)
    second_id = second.id
    assert_receive {:attempt_started, ^second_id, 1}
    assert Media.get_rip!(scope, second.id).status == :completed
  end

  test "cancelling during automatic retry delay prevents a second attempt" do
    ApplicationEnv.put(
      :jack,
      :rip,
      Keyword.put(Application.get_env(:jack, :rip, []), :automatic_retry_ms, 200)
    )

    scope = user_scope_fixture()
    {:ok, rip} = Media.create_and_enqueue_rip(scope, selected_disc(), 4, selected_title())
    job = Repo.get!(Oban.Job, rip.active_job_id)
    parent = self()

    expect(ProcessRunnerMock, :stream, fn on_port_open, args ->
      {rip_id, attempt_number} = attempt_identity(List.last(args))
      send(parent, {:attempt_started, rip_id, attempt_number})
      on_port_open.(self())
      [{:exit, 1}]
    end)

    assert :ok = Media.subscribe_rips(scope)

    worker =
      Task.async(fn ->
        receive do
          :start -> RipWorker.perform(job)
        end
      end)

    Mox.allow(ProcessRunnerMock, self(), worker.pid)
    Sandbox.allow(Jack.Repo, self(), worker.pid)
    send(worker.pid, :start)

    rip_id = rip.id
    assert_receive {:updated, %Rip{id: ^rip_id, status: :retrying}}
    assert {:ok, %Rip{status: :cancelled}} = Media.cancel_rip(scope, rip)
    assert :ok = Task.await(worker, 2_000)
    assert_receive {:attempt_started, ^rip_id, 1}
    refute_receive {:attempt_started, ^rip_id, 2}
    assert [%{attempt_number: 1, status: :failed}] = Ripping.list_attempts(rip.id)
  end

  test "uses a matching alternate drive for validation and ripping" do
    ApplicationEnv.put(:jack, :rip_disc_validator, MakeMKVDiscValidator)
    seed_drive(2)

    scope = user_scope_fixture()
    rip = require_validation(create_and_enqueue_rip(scope))

    expect(ProcessRunnerMock, :stream, 3, fn on_port_open, args ->
      on_port_open.(self())

      cond do
        "info" in args and "disc:4" in args ->
          validation_records(4, "other.m2ts") ++ [{:exit, 0}]

        "info" in args and "disc:2" in args ->
          validation_records(2) ++ [{:exit, 0}]

        "mkv" in args and "disc:2" in args ->
          assert %Jack.Ripper.Operation{drive_index: 2} =
                   Jack.MasterStatus.active_ripper_operation(Jack.MasterStatus.get_state(), :rip)

          File.write!(Path.join(List.last(args), "Example.mkv"), "output")
          [{:exit, 0}]
      end
    end)

    expect(CommandRunnerMock, :run, fn "ffprobe", _args, timeout: 30_000 ->
      {:ok, "codec_name=h264\nwidth=1920\nheight=1080\n", 0}
    end)

    assert :ok = RipWorker.perform(Repo.get!(Oban.Job, rip.active_job_id))
    assert Media.get_rip!(scope, rip.id).status == :completed
    assert Media.get_rip!(scope, rip.id).drive_index == 4
  end

  test "retries unexpected MakeMKV termination once" do
    scope = user_scope_fixture()

    expect(ProcessRunnerMock, :stream, 2, fn on_port_open, args ->
      assert "mkv" in args
      on_port_open.(self())
      []
    end)

    {:ok, rip} = Media.create_and_enqueue_rip(scope, selected_disc(), 4, selected_title())
    job = Oban.Job |> Jack.Repo.get!(rip.active_job_id)

    assert :ok = RipWorker.perform(job)

    failed = Media.get_rip!(scope, rip.id)
    assert failed.status == :failed
    assert failed.error_message == "MakeMKV stopped unexpectedly"
  end

  test "retries a generic MakeMKV runner exception once" do
    scope = user_scope_fixture()

    expect(ProcessRunnerMock, :stream, 2, fn _on_port_open, _args ->
      raise RuntimeError, "runner exploded"
    end)

    {:ok, rip} = Media.create_and_enqueue_rip(scope, selected_disc(), 4, selected_title())
    job = Oban.Job |> Jack.Repo.get!(rip.active_job_id)

    assert :ok = RipWorker.perform(job)

    failed = Media.get_rip!(scope, rip.id)
    assert failed.status == :failed
    assert failed.error_message == "MakeMKV stopped unexpectedly"
    assert length(Ripping.list_attempts(rip.id)) == 2
  end

  test "classifies empty and multiple MKV output failures across the cycle" do
    scope = user_scope_fixture()

    expect(ProcessRunnerMock, :stream, 2, fn on_port_open, args ->
      output_directory = List.last(args)
      on_port_open.(self())

      case Process.get(:output_validation_attempts, 0) do
        0 ->
          Process.put(:output_validation_attempts, 1)
          File.write!(Path.join(output_directory, "Example.mkv"), "")

        _ ->
          File.write!(Path.join(output_directory, "Title1.mkv"), "output")
          File.write!(Path.join(output_directory, "Title2.mkv"), "output")
      end

      [{:exit, 0}]
    end)

    {:ok, rip} = Media.create_and_enqueue_rip(scope, selected_disc(), 4, selected_title())
    job = Oban.Job |> Jack.Repo.get!(rip.active_job_id)

    assert :ok = RipWorker.perform(job)

    failed = Media.get_rip!(scope, rip.id)
    assert failed.status == :failed
    assert failed.error_message == "Multiple MKV outputs were produced"

    assert [
             _first_attempt,
             %{attempt_number: 2, status: :failed, validation_result: :multiple}
           ] = Ripping.list_attempts(rip.id)
  end

  test "fails without retry when the ffprobe executable is missing" do
    scope = user_scope_fixture()

    expect(ProcessRunnerMock, :stream, 1, fn on_port_open, args ->
      on_port_open.(self())
      File.write!(Path.join(List.last(args), "Example.mkv"), "output")
      [{:exit, 0}]
    end)

    expect(CommandRunnerMock, :run, 1, fn "ffprobe", _args, timeout: 30_000 ->
      {:error, :enoent}
    end)

    {:ok, rip} = Media.create_and_enqueue_rip(scope, selected_disc(), 4, selected_title())
    job = Oban.Job |> Jack.Repo.get!(rip.active_job_id)

    assert :ok = RipWorker.perform(job)

    failed = Media.get_rip!(scope, rip.id)
    assert failed.status == :failed
    assert failed.error_message == "ffprobe executable was not found"

    assert [
             %{attempt_number: 1, status: :failed, validation_result: :unprobeable}
           ] = Ripping.list_attempts(rip.id)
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

  defp selected_title(index \\ 0) do
    source_file = "0000#{index}.m2ts"

    %Jack.Ripper.State.Title{
      index: index,
      name: "Main Feature",
      source_file: source_file,
      size_bytes: 1,
      duration: "00:00:01",
      segment_map: source_file
    }
  end

  defp validation_records(drive_index \\ 4, source_file \\ "00000.m2ts") do
    [
      {:line,
       "DRV:#{drive_index},1,999,12,\"Example Drive\",\"Example Disc\",\"/dev/sr#{drive_index}\""},
      {:line, "CINFO:32,0,\"EXAMPLE\""},
      {:line, "TINFO:0,2,0,\"Main Feature\""},
      {:line, "TINFO:0,9,0,\"00:00:01\""},
      {:line, "TINFO:0,11,0,\"1\""},
      {:line, "TINFO:0,16,0,\"#{source_file}\""},
      {:line, "TINFO:0,26,0,\"00000.m2ts\""}
    ]
  end

  defp attempt_identity(output_directory) do
    rip_id =
      output_directory
      |> Path.dirname()
      |> Path.basename()
      |> String.replace_prefix("rip-", "")
      |> String.to_integer()

    attempt_number =
      output_directory
      |> Path.basename()
      |> String.replace_prefix("attempt-", "")
      |> String.to_integer()

    {rip_id, attempt_number}
  end

  defp acquire_optical_lock(owner, attempts \\ 250)

  defp acquire_optical_lock(owner, attempts) when attempts > 0 do
    case Jack.MasterStatus.try_acquire_optical_lock(owner) do
      :ok ->
        :ok

      {:error, :busy} ->
        Process.sleep(1)
        acquire_optical_lock(owner, attempts - 1)
    end
  end

  defp acquire_optical_lock(_owner, 0), do: {:error, :busy}

  defp seed_drive(index) do
    Jack.MasterStatus.ripper_log_message(%DriveScanMessage{
      index: index,
      status: :closed,
      flags: 12,
      disc_type: :blu_ray,
      device_name: "/dev/sr#{index}",
      drive_name: "Example Drive",
      disc_name: "Example Disc"
    })

    Jack.MasterStatus.get_state()
  end
end
