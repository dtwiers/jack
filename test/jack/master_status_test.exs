defmodule Jack.MasterStatusTest do
  use ExUnit.Case, async: false

  alias Jack.MasterStatus
  alias Jack.Ripper.Parser.Messages.Message
  alias Jack.Ripper.State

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
end
