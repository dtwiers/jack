defmodule Jack.MasterStatus do
  @moduledoc """
  SystemStatus is a GenServer that holds current overall system state.
  It powers the StatusBar liveview, which is its main responsibility.
  It takes state from drive status, rip status, encode status, etc.
  """

  use GenServer
  require Logger
  use TypedStruct

  alias Jack.Ripper.State, as: RipperState
  alias Phoenix.PubSub

  typedstruct enforce: true do
    field :ripper_state, RipperState.t(), default: RipperState.new()
    # TODO: figure all that out
    field :encoder_state, map(), default: %{}
    # TODO: figure all this out too
    field :curation_state, map(), default: %{}
  end

  @impl true
  def init(_args) do
    initial_state = %__MODULE__{}
    {:ok, initial_state}
  end

  def start_link() do
    GenServer.start_link(__MODULE__, %{})
  end

  @impl true
  def handle_cast({:ripper_log_message, message, opts}, state) do
    new_ripper_state = RipperState.reduce(message, state.ripper_state, opts)
    new_state = %{state | ripper_state: new_ripper_state}
    update_notify(new_state)
  end

  def ripper_log_message(message, opts \\ []) do
    GenServer.cast(__MODULE__, {:ripper_log_message, message, opts})
  end

  defp update_notify(state) do
    PubSub.broadcast(Jack.PubSub, "ripper_state", state.ripper_state)
    PubSub.broadcast(Jack.PubSub, "master_state", state)
    {:noreply, state}
  end
end
