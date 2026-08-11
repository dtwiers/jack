defmodule Jack.MasterStatusTest do
  use ExUnit.Case, async: false

  import Mox

  alias Jack.MasterStatus
  alias Jack.Ripper.Operation
  alias Jack.Ripper.Parser.Messages.Message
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
      if Port.info(fake_port), do: Port.close(fake_port)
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

  test "optical lock acquisition is global, nonblocking, and owner-specific" do
    assert MasterStatus.try_acquire_optical_lock(:scan) == :ok
    assert MasterStatus.try_acquire_optical_lock(:validation) == {:error, :busy}
    assert MasterStatus.release_optical_lock(:validation) == :ok
    assert MasterStatus.try_acquire_optical_lock(:validation) == {:error, :busy}
    assert MasterStatus.release_optical_lock(:scan) == :ok
    assert MasterStatus.try_acquire_optical_lock(:validation) == :ok
  end
end
