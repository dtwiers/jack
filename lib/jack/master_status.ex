defmodule Jack.MasterStatus do
  @moduledoc """
  Owns and controls Jack's ephemeral, system-wide ripper and encoder hardware state.

  This named GenServer projects active hardware operations, process and port
  identity, drive state, and live progress to subscribers on `"master_state"`.
  Durable and queued business state belongs to PostgreSQL and Oban; curation
  status is derived from database and filesystem inspection.
  """

  use GenServer
  use TypedStruct
  require Logger

  alias Jack.Ripper.Operation
  alias Jack.Ripper.Parser.Messages.DriveScanMessage
  alias Jack.Ripper.ProcessAPI
  alias Jack.Ripper.State, as: RipperState
  alias Phoenix.PubSub

  typedstruct enforce: true do
    field :ripper_state, RipperState.t(), default: RipperState.new()
    field :active_ripper_operations, %{Operation.id() => Operation.t()}, default: %{}
    field :encoder_state, map(), default: %{}
    field :optical_lock, term() | nil, default: nil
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
    if active_operation_for_message?(state, message, opts) do
      try do
        new_ripper_state = RipperState.reduce(message, state.ripper_state, opts)
        new_state = %{state | ripper_state: new_ripper_state}
        update_notify(new_state)
        {:noreply, new_state}
      rescue
        error ->
          Logger.warning("Ignoring invalid MakeMKV state message: #{Exception.message(error)}")
          {:noreply, state}
      end
    else
      {:noreply, state}
    end
  end

  @impl true
  def handle_cast({:register_ripper_operation, %Operation{} = operation}, state) do
    {:noreply, register_operation(state, operation)}
  end

  @impl true
  def handle_cast(:complete_scan, state) do
    {:noreply, complete_scan(state, operation_id_for_kind(state, :scan))}
  end

  @impl true
  def handle_cast({:complete_scan, operation_id}, state) do
    {:noreply, complete_scan(state, operation_id)}
  end

  @impl true
  def handle_cast({:complete_ripper_operation, operation_id_or_kind}, state) do
    {:noreply, complete_ripper_operation(state, operation_id_or_kind)}
  end

  @impl true
  def handle_cast({:fail_ripper_operation, operation_id_or_kind, reason}, state) do
    {:noreply, fail_ripper_operation(state, operation_id_or_kind, reason)}
  end

  @impl true
  def handle_call({:register_ripper_operation, %Operation{} = operation}, _from, state) do
    new_state = register_operation(state, operation)
    {:reply, :ok, new_state}
  end

  @impl true
  def handle_call(:get_state, _from, state) do
    {:reply, state, state}
  end

  @impl true
  def handle_call(:stop_scan, _from, state) do
    {:reply, :ok, cancel_operation(state, operation_id_for_kind(state, :scan))}
  end

  @impl true
  def handle_call({:stop_ripper_operation, operation_id_or_kind}, _from, state) do
    {:reply, :ok, cancel_operation(state, operation_id_or_kind)}
  end

  @impl true
  def handle_call({:stop_rip, rip_id}, _from, state) do
    operation_id =
      Enum.find_value(state.active_ripper_operations, fn
        {operation_id, %Operation{kind: kind, rip_id: ^rip_id}}
        when kind in [:validation, :rip] ->
          operation_id

        _ ->
          nil
      end)

    {:reply, :ok, cancel_operation(state, operation_id)}
  end

  @impl true
  def handle_call({:rip_operation_active, rip_id}, _from, state) do
    active? =
      Enum.any?(state.active_ripper_operations, fn
        {_operation_id, %Operation{kind: kind, rip_id: ^rip_id, status: :running}}
        when kind in [:validation, :rip] ->
          true

        _ ->
          false
      end)

    {:reply, active?, state}
  end

  @impl true
  def handle_call(
        {:try_acquire_optical_lock, owner},
        _from,
        %__MODULE__{optical_lock: nil} = state
      ) do
    {:reply, :ok, %{state | optical_lock: owner}}
  end

  @impl true
  def handle_call(
        {:try_acquire_optical_lock, owner},
        _from,
        %__MODULE__{optical_lock: owner} = state
      ) do
    {:reply, :ok, state}
  end

  @impl true
  def handle_call({:try_acquire_optical_lock, _owner}, _from, state) do
    {:reply, {:error, :busy}, state}
  end

  @impl true
  def handle_call({:release_optical_lock, owner}, _from, %__MODULE__{optical_lock: owner} = state) do
    {:reply, :ok, %{state | optical_lock: nil}}
  end

  @impl true
  def handle_call({:release_optical_lock, _owner}, _from, state) do
    {:reply, :ok, state}
  end

  def get_state do
    GenServer.call(__MODULE__, :get_state)
  end

  def active_ripper_operation(%__MODULE__{} = state, kind) do
    Enum.find_value(state.active_ripper_operations, fn
      {_operation_id, %Operation{kind: ^kind} = operation} -> operation
      _ -> nil
    end)
  end

  def register_ripper_operation(%Operation{} = operation) do
    GenServer.call(__MODULE__, {:register_ripper_operation, operation})
  end

  def ripper_log_message(message, opts \\ []) do
    GenServer.cast(__MODULE__, {:ripper_log_message, message, opts})
  end

  def complete_scan do
    GenServer.cast(__MODULE__, :complete_scan)
  end

  def complete_scan(operation_id) do
    GenServer.cast(__MODULE__, {:complete_scan, operation_id})
  end

  def complete_ripper_operation(operation_id_or_kind) do
    GenServer.cast(__MODULE__, {:complete_ripper_operation, operation_id_or_kind})
  end

  def fail_ripper_operation(operation_id_or_kind, reason) do
    GenServer.cast(__MODULE__, {:fail_ripper_operation, operation_id_or_kind, reason})
  end

  def stop_scan do
    GenServer.call(__MODULE__, :stop_scan)
  end

  def stop_ripper_operation(operation_id_or_kind) do
    GenServer.call(__MODULE__, {:stop_ripper_operation, operation_id_or_kind})
  end

  def stop_rip(rip_id) do
    GenServer.call(__MODULE__, {:stop_rip, rip_id})
  end

  def rip_operation_active?(rip_id) do
    GenServer.call(__MODULE__, {:rip_operation_active, rip_id})
  end

  def try_acquire_optical_lock(owner) do
    GenServer.call(__MODULE__, {:try_acquire_optical_lock, owner})
  end

  def release_optical_lock(owner) do
    GenServer.call(__MODULE__, {:release_optical_lock, owner})
  end

  defp register_operation(state, operation) do
    operation = ensure_operation_id(operation)

    ripper_state = ensure_operation_drive(state.ripper_state, operation)

    new_state = %{
      state
      | ripper_state: ripper_state,
        active_ripper_operations: Map.put(state.active_ripper_operations, operation.id, operation)
    }

    update_notify(new_state)
    new_state
  end

  defp update_notify(state) do
    PubSub.broadcast(Jack.PubSub, "master_state", state)
  end

  defp ensure_drive_operation(ripper_state, drive_index, kind) do
    update_in(ripper_state, [Access.key(:system), Access.key(:drives, [])], fn drives ->
      update_drive_at_index(drives, drive_index, kind)
    end)
  end

  defp ensure_operation_drive(ripper_state, %Operation{drive_index: drive_index, kind: kind})
       when is_integer(drive_index) and kind in [:info, :validation, :rip] do
    ensure_drive_operation(ripper_state, drive_index, kind)
  end

  defp ensure_operation_drive(ripper_state, %Operation{}), do: ripper_state

  defp update_drive_at_index(drives, drive_index, kind) do
    case Enum.find_index(drives, &(&1.index == drive_index)) do
      nil ->
        drives ++
          [
            %RipperState.Drive{
              index: drive_index,
              status: :not_attached,
              operation: operation_for_kind(kind)
            }
          ]

      index ->
        List.update_at(drives, index, &%{&1 | operation: operation_for_kind(kind)})
    end
  end

  defp operation_for_kind(:rip), do: %RipperState.RipOperation{progress: %RipperState.Progress{}}

  defp operation_for_kind(:info),
    do: %RipperState.InfoOperation{progress: %RipperState.Progress{}}

  defp operation_for_kind(:validation),
    do: %RipperState.InfoOperation{progress: %RipperState.Progress{}}

  defp operation_for_kind(_kind), do: nil

  defp ensure_operation_id(%Operation{id: nil} = operation), do: %{operation | id: make_ref()}
  defp ensure_operation_id(%Operation{} = operation), do: operation

  defp active_operation_for_message?(state, message, opts) do
    case Keyword.get(opts, :operation_id) do
      nil ->
        Keyword.get(opts, :operation) == :scan or match?(%DriveScanMessage{}, message)

      operation_id ->
        case Map.get(state.active_ripper_operations, operation_id) do
          %Operation{status: :running, drive_index: drive_index, kind: kind} ->
            drive_index == Keyword.get(opts, :drive_index) and
              operation_kind_matches?(kind, Keyword.get(opts, :operation))

          _ ->
            false
        end
    end
  end

  defp operation_kind_matches?(:validation, :validation), do: true
  defp operation_kind_matches?(:validation, :info), do: true
  defp operation_kind_matches?(kind, kind), do: true
  defp operation_kind_matches?(_kind, _operation), do: false

  defp complete_scan(state, operation_id) do
    {operation, new_state} = remove_operation(state, operation_id)

    new_state =
      if match?(%Operation{status: :cancelled}, operation) do
        new_state
      else
        put_in(new_state.ripper_state.system.status, :success)
      end

    update_notify(new_state)
    new_state
  end

  defp complete_ripper_operation(state, operation_id_or_kind) do
    {_operation, new_state} = remove_operation(state, operation_id_or_kind)
    update_notify(new_state)
    new_state
  end

  defp fail_ripper_operation(state, operation_id_or_kind, reason) do
    {_operation, new_state} = remove_operation(state, operation_id_or_kind)

    new_state = %{
      new_state
      | ripper_state: %{
          new_state.ripper_state
          | system: %{
              new_state.ripper_state.system
              | status: :error,
                errors: [ripper_failure_message(reason) | new_state.ripper_state.system.errors]
            }
        }
    }

    update_notify(new_state)
    new_state
  end

  defp cancel_operation(state, operation_id_or_kind) do
    case operation_by_id_or_kind(state, operation_id_or_kind) do
      nil ->
        state

      {operation_id, %Operation{} = operation} ->
        if is_port(operation.port), do: ProcessAPI.kill(operation.port)

        if is_pid(operation.owner_pid),
          do: send(operation.owner_pid, {:ripper_cancelled, operation_id})

        new_state = %{
          state
          | active_ripper_operations:
              Map.put(state.active_ripper_operations, operation_id, %{
                operation
                | status: :cancelled
              })
        }

        new_state =
          if operation.kind == :scan do
            put_in(new_state.ripper_state.system.status, :cancelled)
          else
            new_state
          end

        update_notify(new_state)
        new_state
    end
  end

  defp remove_operation(state, operation_id_or_kind) do
    case operation_by_id_or_kind(state, operation_id_or_kind) do
      nil ->
        {nil, state}

      {operation_id, operation} ->
        active_ripper_operations = Map.delete(state.active_ripper_operations, operation_id)

        ripper_state =
          if active_drive_operation?(active_ripper_operations, operation.drive_index) do
            state.ripper_state
          else
            clear_drive_operation(state.ripper_state, operation.drive_index)
          end

        {operation,
         %{
           state
           | ripper_state: ripper_state,
             active_ripper_operations: active_ripper_operations,
             optical_lock: release_lock(state.optical_lock, operation_id)
         }}
    end
  end

  defp operation_by_id_or_kind(state, operation_id_or_kind) do
    case Map.fetch(state.active_ripper_operations, operation_id_or_kind) do
      {:ok, operation} -> {operation_id_or_kind, operation}
      :error -> operation_id_for_kind(state, operation_id_or_kind)
    end
  end

  defp operation_id_for_kind(state, kind) do
    Enum.find_value(state.active_ripper_operations, fn
      {operation_id, %Operation{kind: ^kind}} -> operation_id
      _ -> nil
    end)
  end

  defp clear_drive_operation(ripper_state, drive_index) when is_integer(drive_index) do
    update_in(ripper_state.system.drives, fn drives ->
      Enum.map(drives, fn
        %{index: ^drive_index} = drive -> %{drive | operation: nil}
        drive -> drive
      end)
    end)
  end

  defp clear_drive_operation(ripper_state, _drive_index), do: ripper_state

  defp active_drive_operation?(active_ripper_operations, drive_index)
       when is_integer(drive_index) do
    Enum.any?(active_ripper_operations, fn
      {_operation_id, %Operation{status: :running, drive_index: ^drive_index, kind: kind}}
      when kind in [:info, :validation, :rip] ->
        true

      _ ->
        false
    end)
  end

  defp active_drive_operation?(_active_ripper_operations, _drive_index), do: false

  defp release_lock(operation_id, operation_id), do: nil
  defp release_lock(lock_owner, _operation_id), do: lock_owner

  defp ripper_failure_message(:enoent) do
    "makemkvcon executable was not found. Install MakeMKV or set JACK_MAKEMKVCON_PATH."
  end

  defp ripper_failure_message(reason), do: "makemkvcon could not start: #{inspect(reason)}"
end
