defmodule Jack.MasterStatusTest do
  use ExUnit.Case, async: false

  import Mox

  alias Jack.MasterStatus
  alias Jack.Ripper.Operation
  alias Jack.Ripper.Parser.Messages.Message
  alias Jack.Ripper.Parser.Messages.ProgressBarValues
  alias Jack.Ripper.ProcessMock
  alias Jack.Ripper.State

  setup :verify_on_exit!
  setup :isolate_master_status

  defp isolate_master_status(_context) do
    Jack.TestSupport.MasterStatus.setup_isolated_master_status()
  end

  test "fresh state excludes curation state" do
    state = MasterStatus.get_state()

    assert state == %MasterStatus{}
    refute Map.has_key?(state, :curation_state)
  end

  test "state updates broadcast only on master_state" do
    Phoenix.PubSub.subscribe(Jack.PubSub, "master_state")
    Phoenix.PubSub.subscribe(Jack.PubSub, "ripper_state")

    MasterStatus.ripper_log_message(
      %Message{code: 1005, message: "Scan started", params: []},
      operation: :scan
    )

    assert_receive %MasterStatus{ripper_state: %State{system: %{status: :in_progress}}}, 1_000
    refute_receive %State{}, 50
  end

  test "operations are keyed, completed, and cancelled by their exact IDs" do
    Phoenix.PubSub.subscribe(Jack.PubSub, "master_state")
    first_id = make_ref()
    second_id = make_ref()
    fake_port = Port.open({:spawn, "cat"}, [])

    on_exit(fn ->
      close_port(fake_port)
    end)

    MasterStatus.register_ripper_operation(%Operation{
      id: first_id,
      kind: :info,
      drive_index: 0,
      port: fake_port,
      owner_pid: self()
    })

    assert_receive %MasterStatus{active_ripper_operations: active_operations}, 1_000
    assert Map.has_key?(active_operations, first_id)

    MasterStatus.register_ripper_operation(%Operation{
      id: second_id,
      kind: :rip,
      drive_index: 1,
      owner_pid: self()
    })

    assert_receive %MasterStatus{active_ripper_operations: active_operations}, 1_000
    assert Map.has_key?(active_operations, second_id)

    expect(ProcessMock, :kill, fn ^fake_port -> :ok end)
    allow(ProcessMock, self(), Jack.MasterStatus)

    assert MasterStatus.stop_ripper_operation(first_id) == :ok

    assert_receive %MasterStatus{active_ripper_operations: active_operations}, 1_000
    assert active_operations[first_id].status == :cancelled
    assert active_operations[second_id].status == :running

    MasterStatus.complete_ripper_operation(first_id)

    assert_receive %MasterStatus{active_ripper_operations: active_operations}, 1_000
    refute Map.has_key?(active_operations, first_id)
    assert Map.has_key?(active_operations, second_id)
  end

  defp close_port(port) do
    if Port.info(port), do: Port.close(port)
  rescue
    ArgumentError -> :ok
  end

  test "stops validation for the Rip that owns the operation" do
    operation_id = make_ref()
    fake_port = Port.open({:spawn, "cat"}, [])

    on_exit(fn ->
      close_port(fake_port)
    end)

    MasterStatus.register_ripper_operation(%Operation{
      id: operation_id,
      kind: :validation,
      drive_index: 4,
      port: fake_port,
      owner_pid: self(),
      rip_id: 123
    })

    expect(ProcessMock, :kill, fn ^fake_port -> :ok end)
    allow(ProcessMock, self(), Jack.MasterStatus)

    assert :ok = MasterStatus.stop_rip(123)
    assert MasterStatus.get_state().active_ripper_operations[operation_id].status == :cancelled
    assert_receive {:ripper_cancelled, ^operation_id}
  end

  test "ignores stale progress after an operation completes" do
    operation_id = make_ref()

    MasterStatus.register_ripper_operation(%Operation{
      id: operation_id,
      kind: :info,
      drive_index: 0,
      owner_pid: self()
    })

    assert %MasterStatus{} = MasterStatus.get_state()

    MasterStatus.complete_ripper_operation(operation_id)
    assert %MasterStatus{active_ripper_operations: %{}} = MasterStatus.get_state()

    MasterStatus.ripper_log_message(
      %ProgressBarValues{current: 1, total: 1, max: 1},
      drive_index: 0,
      operation: :info,
      operation_id: operation_id
    )

    assert %MasterStatus{active_ripper_operations: %{}} = MasterStatus.get_state()
  end

  test "keeps a newer drive operation when an older operation completes" do
    info_operation_id = make_ref()
    validation_operation_id = make_ref()

    MasterStatus.register_ripper_operation(%Operation{
      id: info_operation_id,
      kind: :info,
      drive_index: 0,
      owner_pid: self()
    })

    assert %MasterStatus{} = MasterStatus.get_state()

    MasterStatus.register_ripper_operation(%Operation{
      id: validation_operation_id,
      kind: :validation,
      drive_index: 0,
      owner_pid: self()
    })

    assert %MasterStatus{} = MasterStatus.get_state()

    MasterStatus.complete_ripper_operation(info_operation_id)
    assert %MasterStatus{} = MasterStatus.get_state()

    MasterStatus.ripper_log_message(
      %ProgressBarValues{current: 1, total: 1, max: 1},
      drive_index: 0,
      operation: :info,
      operation_id: validation_operation_id
    )

    assert %State{
             system: %{
               drives: [
                 %State.Drive{
                   index: 0,
                   operation: %State.InfoOperation{
                     progress: %State.Progress{current_progress: 1, total_progress: 1, max: 1}
                   }
                 }
               ]
             }
           } = MasterStatus.get_state().ripper_state
  end

  test "optical lock acquisition is global, nonblocking, and owner-specific" do
    assert MasterStatus.try_acquire_optical_lock(:scan) == :ok
    assert MasterStatus.try_acquire_optical_lock(:validation) == {:error, :busy}
    assert MasterStatus.release_optical_lock(:validation) == :ok
    assert MasterStatus.try_acquire_optical_lock(:validation) == {:error, :busy}
    assert MasterStatus.release_optical_lock(:scan) == :ok
    assert MasterStatus.try_acquire_optical_lock(:validation) == :ok
  end
end
