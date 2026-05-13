defmodule JackWeb.StatusBarLive do
  use JackWeb, :live_view

  alias Jack.MasterStatus
  alias Phoenix.PubSub
  import JackWeb.Components.StatusCard

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      PubSub.subscribe(Jack.PubSub, "master_state")
    end

    state = MasterStatus.get_state()

    {:ok, assign(socket, derive_state(nil, state))}
  end

  @impl true
  def handle_info(%MasterStatus{} = state, socket) do
    {:noreply, assign(socket, derive_state(socket.assigns, state))}
  end

  @impl true
  def handle_info(:close_scanning_card, socket) do
    {:noreply, assign(socket, scan_card_variant: :minimized)}
  end

  @impl true
  def handle_info(:close_info_card, socket) do
    {:noreply, assign(socket, info_card_variant: :minimized)}
  end

  @impl true
  def handle_event("cancel_job", %{"id" => "scanning-progress"}, socket) do
    MasterStatus.stop_scan()
    {:noreply, socket}
  end

  def handle_event("cancel_job", %{"id" => "info-progress"}, socket) do
    MasterStatus.stop_ripper_operation(:info)
    {:noreply, socket}
  end

  @impl true
  def handle_event("collapse", %{"id" => "scanning-progress"}, socket) do
    {:noreply, assign(socket, scan_card_variant: :minimized)}
  end

  @impl true
  def handle_event("expand", %{"id" => "scanning-progress"}, socket) do
    {:noreply, assign(socket, scan_card_variant: :full)}
  end

  @impl true
  def handle_event("collapse", %{"id" => "info-progress"}, socket) do
    {:noreply, assign(socket, info_card_variant: :minimized)}
  end

  @impl true
  def handle_event("expand", %{"id" => "info-progress"}, socket) do
    {:noreply, assign(socket, info_card_variant: :full)}
  end

  defp derive_state(old_state, state) do
    old_state = old_state || %{}
    scan_status = state.ripper_state.system.status
    progress = state.ripper_state.system.progress

    info_operation = state.active_ripper_operations[:info]
    info_drive = info_drive(state.ripper_state, info_operation)
    info_progress = info_progress(info_drive)
    info_status = info_status(info_operation)

    %{
      state: state,
      scan_status: scan_status,
      scan_task: scan_task_label(scan_status, progress),
      scan_current_progress: (progress.current_progress || 0.0) / (progress.max || 1.0) * 100.0,
      scan_card_variant: scan_card_variant(old_state, scan_status),
      info_operation: info_operation || %{},
      info_status: info_status,
      info_task: info_task(info_status, info_progress),
      info_current_progress:
        normalize_progress(
          Map.get(info_progress, :current_progress),
          Map.get(info_progress, :max)
        ),
      info_total_progress:
        normalize_progress(Map.get(info_progress, :total_progress), Map.get(info_progress, :max)),
      info_card_variant: info_card_variant(old_state, info_status)
    }
    |> schedule_close_scanning_card(old_state)
    |> schedule_close_info_card(old_state)
  end

  defp scan_task_label(scan_status, progress) do
    case scan_status do
      :not_started -> "Idle"
      :in_progress -> progress.current_task
      :success -> "Scan Complete!"
      :cancelled -> "Cancelled"
      :error -> "ERROR!"
    end
  end

  defp scan_card_variant(old_state, scan_status) do
    if starting_scanning?(scan_status, old_state) do
      :full
    else
      Map.get(
        old_state,
        :scan_card_variant,
        if(scan_status == :in_progress, do: :full, else: :minimized)
      )
    end
  end

  defp info_card_variant(old_state, info_status) do
    if starting_info_scan?(info_status, old_state) do
      :full
    else
      Map.get(
        old_state,
        :info_card_variant,
        if(info_status == :running, do: :full, else: :minimized)
      )
    end
  end

  defp schedule_close_scanning_card(%{scan_status: :success} = state, %{scan_status: old})
       when old != :success do
    Process.send_after(self(), :close_scanning_card, 3_000)
    state
  end

  defp schedule_close_scanning_card(state, _), do: state

  defp schedule_close_info_card(%{info_status: :success} = state, %{info_status: old})
       when old != :success do
    Process.send_after(self(), :close_info_card, 3_000)
    state
  end

  defp schedule_close_info_card(%{info_status: :success} = state, _old_state) do
    Process.send_after(self(), :close_info_card, 3_000)
    state
  end

  defp schedule_close_info_card(state, _), do: state

  defp starting_scanning?(:in_progress, %{scan_status: old}) when old != :in_progress, do: true
  defp starting_scanning?(_, _), do: false

  defp starting_info_scan?(:running, %{info_status: old}) when old != :running, do: true
  defp starting_info_scan?(:running, _), do: true
  defp starting_info_scan?(_, _), do: false

  defp info_drive(_ripper_state, nil), do: nil

  alias Jack.Ripper.State, as: RipperState

  defp info_drive(ripper_state, info_operation) do
    RipperState.get_drive_by_index(ripper_state, info_operation.drive_index)
  end

  defp info_progress(nil), do: %{}
  defp info_progress(%{operation: %{progress: progress}}), do: progress || %{}
  defp info_progress(_), do: %{}

  defp info_status(nil), do: :not_started
  defp info_status(%{status: status}) when not is_nil(status), do: status
  defp info_status(_), do: :not_started

  defp info_task(:not_started, _progress), do: "Idle"

  defp info_task(:running, %{current_task: current_task}) when is_binary(current_task),
    do: current_task

  defp info_task(:running, %{overall_task: overall_task}) when is_binary(overall_task),
    do: overall_task

  defp info_task(:running, _progress), do: "Scanning Disc"
  defp info_task(:success, _progress), do: "Disc Scan Complete!"
  defp info_task(:cancelled, _progress), do: "Cancelled"
  defp info_task(:error, _progress), do: "ERROR!"
  defp info_task(_status, _progress), do: "Idle"

  defp normalize_progress(nil, _max), do: 0.0
  defp normalize_progress(_value, nil), do: 0.0
  defp normalize_progress(_value, 0), do: 0.0

  defp normalize_progress(value, max) do
    value / max * 100.0
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="">
      <footer variant="default" class="bg-base-300 bordee-t border-ndeutral">
        <div class="max-w-7xl mx-auto px-4 py-6 flex flex-col gap-8">
          <.status_card
            id="scanning-progress"
            title="Drive Scanning Progress"
            variant={@scan_card_variant}
            in_progress?={@scan_status == :in_progress}
            current_status={@scan_task}
            current_progress={@scan_current_progress}
            show_total?={false}
          >
            <:status_icon>
              <%= case @scan_status do %>
                <% :success -> %>
                  <.icon
                    name="hero-check"
                    class="bg-success size-8"
                  />
                <% :not_started -> %>
                  <.icon
                    name="hero-question-mark-circle"
                    class="bg-info size-8"
                  />
                <% status when status in [:cancelled, :error] -> %>
                  <.icon
                    name="hero-x-mark"
                    class="bg-error size-8"
                  />
              <% end %>
            </:status_icon>
          </.status_card>
          <.status_card
            id="info-progress"
            title="Disc Scanning Progress"
            variant={@info_card_variant}
            in_progress?={@info_status == :running}
            current_status={@info_task}
            current_progress={@info_current_progress}
            total_progress={@info_total_progress}
            show_total?={true}
          >
            <:status_icon>
              <%= case @info_status do %>
                <% :success -> %>
                  <.icon
                    name="hero-check"
                    class="bg-success size-8"
                  />
                <% :not_started -> %>
                  <.icon
                    name="hero-question-mark-circle"
                    class="bg-info size-8"
                  />
                <% status when status in [:cancelled, :error] -> %>
                  <.icon
                    name="hero-x-mark"
                    class="bg-error size-8"
                  />
              <% end %>
            </:status_icon>
          </.status_card>
        </div>
      </footer>
    </div>
    """
  end
end
