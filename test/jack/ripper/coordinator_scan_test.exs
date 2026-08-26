defmodule Jack.Ripper.CoordinatorScanTest do
  use ExUnit.Case, async: false

  import Mox

  alias Jack.MasterStatus
  alias Jack.Ripper.Coordinator
  alias Jack.Ripper.ProcessMock
  alias Jack.Ripper.ProcessRunnerMock
  alias Jack.Ripper.State
  alias Jack.Ripper.State.Progress

  setup :verify_on_exit!
  setup :isolate_master_status

  defp isolate_master_status(_context) do
    Jack.TestSupport.MasterStatus.setup_isolated_master_status()
    Mox.stub_with(ProcessMock, Jack.Ripper.Process)
    :ok
  end

  test "coordinator scan builds master status from makemkvcon output" do
    fixture =
      File.read!(
        "test/support/files/makemkvcon_-r_--messages=-stdout_--progress=-stdout_info_disc_9999_open_drive.txt"
      )

    lines =
      fixture
      |> String.split("\n", trim: true)
      |> Enum.map(&{:line, &1})
      |> Kernel.++([{:exit, 0}])

    parent = self()
    Phoenix.PubSub.subscribe(Jack.PubSub, "master_state")

    expect(ProcessRunnerMock, :stream, fn _on_port_open,
                                          [
                                            "-r",
                                            "--messages=-stdout",
                                            "--progress=-stdout",
                                            "info",
                                            "disc:9999"
                                          ] ->
      Stream.each(lines, fn item -> send(parent, {:streamed, item}) end)
    end)

    task = Coordinator.scan()

    assert_receive {:streamed,
                    {:line,
                     "MSG:1005,0,1,\"MakeMKV v1.18.2 linux(x64-release) started\",\"%1 started\",\"MakeMKV v1.18.2 linux(x64-release)\""}}

    assert %Task{} = task
    assert Task.await(task, 1_000) == :ok

    assert_receive %MasterStatus{
                     active_ripper_operations: %{},
                     ripper_state: %State{system: %{status: :success}}
                   },
                   1_000

    state = MasterStatus.get_state()

    assert %State{} = state.ripper_state
    assert length(state.ripper_state.system.drives) == 16

    assert %Progress{
             overall_task: "Scanning CD-ROM devices",
             current_task: "Scanning CD-ROM devices",
             total_progress: 0,
             current_progress: 0,
             max: 65_536
           } = state.ripper_state.system.progress

    assert Enum.map(state.ripper_state.system.messages, & &1.code) == [5010, 5075, 1005]

    assert Enum.any?(state.ripper_state.system.drives, fn drive ->
             drive.index == 0 and drive.status == :open and drive.device_name == "/dev/sr0"
           end)

    assert state.ripper_state.system.errors == []
  end

  @tag capture_log: true
  test "coordinator reports a missing MakeMKV executable" do
    Phoenix.PubSub.subscribe(Jack.PubSub, "master_state")

    expect(ProcessRunnerMock, :stream, fn _on_port_open,
                                          [
                                            "-r",
                                            "--messages=-stdout",
                                            "--progress=-stdout",
                                            "info",
                                            "disc:9999"
                                          ] ->
      exit(:enoent)
    end)

    task = Coordinator.scan()

    assert Task.await(task, 1_000) == {:error, {:launch_failed, :enoent}}

    assert_receive %MasterStatus{
                     active_ripper_operations: %{},
                     ripper_state: %State{system: %{status: :error, errors: [error | _]}}
                   },
                   1_000

    assert error =~ "not found"
  end

  test "master status can stop an in-progress scan globally" do
    parent = self()
    caller = self()
    fake_port = Port.open({:spawn, "cat"}, [])
    Phoenix.PubSub.subscribe(Jack.PubSub, "master_state")

    expect(ProcessRunnerMock, :stream, fn on_port_open,
                                          [
                                            "-r",
                                            "--messages=-stdout",
                                            "--progress=-stdout",
                                            "info",
                                            "disc:9999"
                                          ] ->
      on_port_open.(fake_port)
      send(parent, {:scan_stream_started, self()})

      Stream.resource(
        fn -> :running end,
        fn
          :running ->
            receive do
              :release_exit -> {[{:exit, 0}], :done}
            after
              50 ->
                {[{:line, "PRGV:0,0,65536"}], :running}
            end

          :done ->
            {:halt, :done}
        end,
        fn _ -> send(caller, :stream_disposed) end
      )
    end)

    task = Coordinator.scan()

    assert_receive {:scan_stream_started, worker_pid}

    expect(ProcessMock, :kill, fn port ->
      assert port == fake_port
      send(worker_pid, :release_exit)
      send(parent, :kill_called)
      :ok
    end)

    allow(ProcessMock, self(), Jack.MasterStatus)

    assert MasterStatus.stop_scan() == :ok

    assert_receive :kill_called, 1_000
    assert_receive :stream_disposed, 1_000
    assert Task.await(task, 1_000) == :ok
    refute Process.alive?(worker_pid)

    assert_receive %MasterStatus{
                     active_ripper_operations: %{},
                     ripper_state: %State{system: %{status: :cancelled}}
                   },
                   1_000

    assert MasterStatus.get_state().ripper_state.system.status == :cancelled
  end

  test "coordinator does not start an optical operation while the global lock is held" do
    assert MasterStatus.try_acquire_optical_lock(:validation) == :ok

    task = Coordinator.info(0)

    assert %Task{} = task
    assert Task.await(task, 1_000) == {:error, :optical_lock_unavailable}
    assert MasterStatus.get_state().active_ripper_operations == %{}
  end
end
