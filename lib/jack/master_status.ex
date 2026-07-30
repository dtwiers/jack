defmodule Jack.MasterStatus do
  @moduledoc """
  Owns and controls Jack's ephemeral, system-wide ripper and encoder hardware state.

  This named GenServer projects active hardware operations, process and port
  identity, drive state, and live progress to subscribers on `"master_state"`.
  Durable and queued business state belongs to PostgreSQL and Oban; curation
  status is derived from database and filesystem inspection.
  """

  use GenServer
  require Logger
  use TypedStruct

  alias Jack.Ripper.Operation
  alias Jack.Ripper.ProcessAPI
  alias Jack.Ripper.State, as: RipperState
  alias Phoenix.PubSub

  typedstruct enforce: true do
    field :ripper_state, RipperState.t(), default: RipperState.new()
    field :active_ripper_operations, %{Operation.kind() => Operation.t()}, default: %{}
    field :encoder_state, map(), default: %{}
  end

  @impl true
  def init(_args) do
    {:ok, %__MODULE__{}}
  end

  def start_link(_) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  @impl true
  def handle_cast({:ripper_log_message, message, opts}, state) do
    new_ripper_state = RipperState.reduce(message, state.ripper_state, opts)
    new_state = %{state | ripper_state: new_ripper_state}
    update_notify(new_state)
    {:noreply, new_state}
  end

  @impl true
  def handle_cast(
        {:register_ripper_operation, %Operation{drive_index: drive_index} = operation},
        state
      )
      when is_integer(drive_index) do
    new_state =
      state
      |> put_in(
        [Access.key(:ripper_state)],
        ensure_drive_operation(state.ripper_state, drive_index, operation.kind)
      )
      |> put_in(
        [Access.key(:active_ripper_operations)],
        Map.put(state.active_ripper_operations, operation.kind, operation)
      )

    {:noreply, new_state}
  end

  @impl true
  def handle_cast({:register_ripper_operation, %Operation{} = operation}, state) do
    {:noreply,
     %{
       state
       | active_ripper_operations:
           Map.put(state.active_ripper_operations, operation.kind, operation)
     }}
  end

  @impl true
  def handle_cast(:complete_scan, state) do
    new_state =
      state
      |> update_in([Access.key(:active_ripper_operations)], &Map.delete(&1, :scan))
      |> put_in([Access.key(:ripper_state), Access.key(:system), Access.key(:status)], :success)

    update_notify(new_state)
    {:noreply, new_state}
  end

  @impl true
  def handle_cast({:complete_ripper_operation, kind}, state) do
    new_state = %{
      state
      | active_ripper_operations: Map.delete(state.active_ripper_operations, kind)
    }

    update_notify(new_state)
    {:noreply, new_state}
  end

  @impl true
  def handle_call(:get_state, _from, state) do
    {:reply, state, state}
  end

  @impl true
  def handle_call(:stop_scan, _from, state) do
    case Map.get(state.active_ripper_operations, :scan) do
      nil ->
        {:reply, :ok, state}

      %Operation{port: port} = operation ->
        ProcessAPI.kill(port)

        new_state =
          state
          |> put_in(
            [Access.key(:ripper_state), Access.key(:system), Access.key(:status)],
            :cancelled
          )
          |> put_in(
            [Access.key(:active_ripper_operations)],
            Map.put(state.active_ripper_operations, :scan, %{operation | status: :cancelled})
          )

        update_notify(new_state)
        {:reply, :ok, new_state}
    end
  end

  @impl true
  def handle_call({:stop_ripper_operation, kind}, _from, state) do
    case Map.get(state.active_ripper_operations, kind) do
      nil ->
        {:reply, :ok, state}

      %Operation{port: port} = operation ->
        ProcessAPI.kill(port)

        new_state =
          put_in(
            state,
            [Access.key(:active_ripper_operations)],
            Map.put(state.active_ripper_operations, kind, %{operation | status: :cancelled})
          )

        update_notify(new_state)
        {:reply, :ok, new_state}
    end
  end

  def get_state do
    GenServer.call(__MODULE__, :get_state)
  end

  def register_ripper_operation(%Operation{} = operation) do
    GenServer.cast(__MODULE__, {:register_ripper_operation, operation})
  end

  def ripper_log_message(message, opts \\ []) do
    GenServer.cast(__MODULE__, {:ripper_log_message, message, opts})
  end

  def complete_scan do
    GenServer.cast(__MODULE__, :complete_scan)
  end

  def complete_ripper_operation(kind) do
    GenServer.cast(__MODULE__, {:complete_ripper_operation, kind})
  end

  def stop_scan do
    GenServer.call(__MODULE__, :stop_scan)
  end

  def stop_ripper_operation(kind) do
    GenServer.call(__MODULE__, {:stop_ripper_operation, kind})
  end

  defp update_notify(state) do
    PubSub.broadcast(Jack.PubSub, "master_state", state)
  end

  defp ensure_drive_operation(ripper_state, drive_index, kind) do
    update_in(ripper_state, [Access.key(:system), Access.key(:drives, [])], fn drives ->
      update_drive_at_index(drives, drive_index, kind)
    end)
  end

  defp update_drive_at_index(drives, drive_index, kind) do
    case Enum.find_index(drives, &(&1.index == drive_index)) do
      nil -> drives
      index -> List.update_at(drives, index, &%{&1 | operation: operation_for_kind(kind)})
    end
  end

  defp operation_for_kind(:rip), do: %RipperState.RipOperation{progress: %RipperState.Progress{}}

  defp operation_for_kind(:info),
    do: %RipperState.InfoOperation{progress: %RipperState.Progress{}}

  defp operation_for_kind(_kind), do: nil
end
