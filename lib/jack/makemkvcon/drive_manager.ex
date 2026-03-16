defmodule Jack.Makemkvcon.DriveManager do
  @moduledoc """
  GenServer that manages drive state globally.
  Holds state across LiveView connections and broadcasts updates via PubSub.
  """

  use GenServer

  alias Jack.Makemkvcon.{Executor, Output}

  @topic "drive_manager"

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def get_state do
    GenServer.call(__MODULE__, :get_state)
  end

  def scan_drives do
    GenServer.cast(__MODULE__, :scan_drives)
  end

  def load_disc(drive_index) do
    GenServer.cast(__MODULE__, {:load_disc, drive_index})
  end

  def cancel_load do
    GenServer.cast(__MODULE__, :cancel_load)
  end

  def cancel_load do
    GenServer.cast(__MODULE__, :cancel_load)
  end

  def start_rip(drive_index, title_indices, output_path) do
    GenServer.cast(__MODULE__, {:start_rip, drive_index, title_indices, output_path})
  end

  def subscribe do
    Phoenix.PubSub.subscribe(Jack.PubSub, @topic)
  end

  def unsubscribe do
    Phoenix.PubSub.unsubscribe(Jack.PubSub, @topic)
  end

  def reset do
    GenServer.cast(__MODULE__, :reset)
  end

  @impl true
  def init(_opts) do
    {:ok, %{parsed_state: nil, loading_drive: nil, selected_drive: nil}}
  end

  @impl true
  def handle_call(:get_state, _from, state) do
    result = %{
      drives: (state.parsed_state && state.parsed_state.drives) || %{},
      disc: state.parsed_state && state.parsed_state.disc,
      loading_drive: state.loading_drive,
      selected_drive: state.selected_drive
    }

    {:reply, result, state}
  end

  @impl true
  def handle_cast(:scan_drives, state) do
    spawn_task(fn -> Executor.info(9999) end, :scan_complete)
    {:noreply, state}
  end

  @impl true
  def handle_cast({:load_disc, drive_index}, state) do
    already_loaded =
      state.selected_drive == drive_index && state.parsed_state && state.parsed_state.disc

    if already_loaded do
      {:noreply, state}
    else
      spawn_task(fn -> Executor.info(drive_index) end, {:load_complete, drive_index})

      new_state = %{state | loading_drive: drive_index, selected_drive: drive_index}
      broadcast_state(new_state)
      {:noreply, new_state}
    end
  end

  @impl true
  def handle_cast(:reset, _state) do
    {:noreply, %{parsed_state: nil, loading_drive: nil, selected_drive: nil}}
  end

  @impl true
  def handle_info({:task_result, :scan_complete, output}, state) do
    parsed_state = Output.accumulate_state(output)
    new_state = %{state | parsed_state: parsed_state, loading_drive: nil}
    broadcast_state(new_state)
    {:noreply, new_state}
  end

  @impl true
  def handle_info({:task_result, {:load_complete, drive_index}, output}, state) do
    parsed_state = Output.accumulate_state(output)

    new_state = %{
      state
      | parsed_state: parsed_state,
        loading_drive: nil,
        selected_drive: drive_index
    }

    broadcast_state(new_state)
    {:noreply, new_state}
  end

  defp spawn_task(fun, tag) do
    parent = self()

    spawn(fn ->
      output = fun.()
      send(parent, {:task_result, tag, output})
    end)
  end

  defp broadcast_state(state) do
    result = %{
      drives: (state.parsed_state && state.parsed_state.drives) || %{},
      disc: state.parsed_state && state.parsed_state.disc,
      loading_drive: state.loading_drive,
      selected_drive: state.selected_drive
    }

    Phoenix.PubSub.broadcast(Jack.PubSub, @topic, {:state_updated, result})
  end
end
