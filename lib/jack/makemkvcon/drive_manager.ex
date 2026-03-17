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
    {:ok,
     %{
       parsed_state: nil,
       loading_drive: nil,
       loading_progress: nil,
       selected_drive: nil,
       scanning: false,
       scanning_progress: nil
     }}
  end

  @impl true
  def handle_call(:get_state, _from, state) do
    result = %{
      drives: (state.parsed_state && state.parsed_state.drives) || %{},
      disc: state.parsed_state && state.parsed_state.disc,
      loading_drive: state.loading_drive,
      loading_progress: state.loading_progress,
      selected_drive: state.selected_drive,
      scanning: state.scanning,
      scanning_progress: state.scanning_progress
    }

    {:reply, result, state}
  end

  @impl true
  def handle_cast(:scan_drives, state) do
    callback = build_single_operation_progress_callback(self(), :scan_progress)
    spawn_task(fn -> Executor.scan(callback: callback) end, :scan_complete)
    new_state = %{state | scanning: true, scanning_progress: nil}
    broadcast_state(new_state)
    {:noreply, new_state}
  end

  @impl true
  def handle_cast({:load_disc, drive_index}, state) do
    already_loaded =
      state.selected_drive == drive_index && state.parsed_state && state.parsed_state.disc

    if already_loaded do
      {:noreply, state}
    else
      callback = build_single_operation_progress_callback(self(), {:load_progress, drive_index})

      spawn_task(
        fn -> Executor.info(drive_index, callback: callback) end,
        {:load_complete, drive_index}
      )

      new_state = %{
        state
        | loading_drive: drive_index,
          loading_progress: nil,
          selected_drive: drive_index
      }

      broadcast_state(new_state)
      {:noreply, new_state}
    end
  end

  @impl true
  def handle_cast(:reset, _state) do
    {:noreply,
     %{
       parsed_state: nil,
       loading_drive: nil,
       loading_progress: nil,
       selected_drive: nil,
       scanning: false,
       scanning_progress: nil
     }}
  end

  @impl true
  def handle_info({:task_result, :scan_complete, output}, state) do
    parsed_state = Output.accumulate_state(output)

    new_state = %{
      state
      | parsed_state: parsed_state,
        loading_drive: nil,
        scanning: false,
        scanning_progress: nil
    }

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
        loading_progress: nil,
        selected_drive: drive_index
    }

    broadcast_state(new_state)
    {:noreply, new_state}
  end

  @impl true
  def handle_info({:scan_progress, progress}, state) do
    new_state = %{state | scanning_progress: progress}
    broadcast_state(new_state)
    {:noreply, new_state}
  end

  @impl true
  def handle_info({:load_progress, drive_index, progress}, state) do
    if state.loading_drive == drive_index do
      new_state = %{state | loading_progress: progress}
      broadcast_state(new_state)
      {:noreply, new_state}
    else
      {:noreply, state}
    end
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
      loading_progress: state.loading_progress,
      selected_drive: state.selected_drive,
      scanning: state.scanning,
      scanning_progress: state.scanning_progress
    }

    Phoenix.PubSub.broadcast(Jack.PubSub, @topic, {:state_updated, result})
  end

  defp build_single_operation_progress_callback(parent, tag) do
    fn
      {:progress, state, %Jack.Makemkvcon.Messages.ProgressBarValues{}} ->
        case tag do
          {:load_progress, drive_index} ->
            send(parent, {:load_progress, drive_index, single_operation_progress(state)})

          other ->
            send(parent, {other, single_operation_progress(state)})
        end

      {:progress, _state, _message} ->
        :ok

      {:port_opened, _port, _os_pid} ->
        :ok
    end
  end

  defp single_operation_progress(state) do
    {current_percent, total_percent} = calculate_percents(state)

    %{
      current_item_name: state.progress && state.progress.current && state.progress.current.name,
      operation_name: state.progress && state.progress.total && state.progress.total.name,
      title_progress: current_percent,
      total_progress: total_percent
    }
  end

  defp calculate_percents(state) do
    if state.progress && state.progress.values do
      {
        calculate_percent(state.progress.values.current, state.progress.values.max),
        calculate_percent(state.progress.values.total, state.progress.values.max)
      }
    else
      {0.0, 0.0}
    end
  end

  defp calculate_percent(_value, 0), do: 0.0
  defp calculate_percent(value, max), do: (value / max * 100) |> Float.round(1)
end
