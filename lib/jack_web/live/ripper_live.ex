defmodule JackWeb.RipperLive do
  use JackWeb, :live_view

  alias Jack.Makemkvcon.{DriveManager, RipManager}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.ripper_app flash={@flash} current_scope={@current_scope}>
      <div class="space-y-6">
        <div class="flex items-center justify-between">
          <div>
            <h1 class="text-2xl font-bold">Disc Ripper</h1>
            <p class="text-base-content/70">Scan drives and rip discs to MKV</p>
          </div>
          <.button
            phx-click="scan_drives"
            phx-disable-with="Scanning..."
            disabled={@scanning or @loading_drive != nil}
          >
            <.icon
              name="hero-arrow-path"
              class={"size-4 mr-2 #{if @scanning, do: "animate-spin", else: ""}"}
            /> Scan Drives
          </.button>
        </div>

        <div :if={@scanning} class="flex items-center gap-2 text-base-content/70">
          <.icon name="hero-arrow-path" class="size-4 animate-spin" />
          <span>Scanning drives...</span>
        </div>

        <div :if={!@scanning and @drives == %{}} class="text-center py-12 text-base-content/50">
          <.icon name="hero-circle-stack" class="size-12 mx-auto mb-4 opacity-50" />
          <p>No drives detected. Click "Scan Drives" to refresh.</p>
        </div>

        <div :if={@drives != %{}} class="space-y-4">
          <.drive_list
            drives={@drives}
            disc={@disc}
            loading_drive={@loading_drive}
            selected_drive={@selected_drive}
          />
        </div>
      </div>
    </Layouts.ripper_app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    DriveManager.subscribe()
    RipManager.subscribe()

    state = DriveManager.get_state()
    jobs = RipManager.get_jobs()

    push_status_bar(
      state.scanning,
      state.loading_drive,
      jobs,
      state.scanning_progress,
      state.loading_progress
    )

    {:ok,
     socket
     |> assign(:drives, state.drives)
     |> assign(:disc, state.disc)
     |> assign(:loading_drive, state.loading_drive)
     |> assign(:selected_drive, state.selected_drive)
     |> assign(:scanning, state.scanning)}
  end

  @impl true
  def handle_event("scan_drives", _params, socket) do
    DriveManager.scan_drives()

    push_status_bar(
      true,
      socket.assigns.loading_drive,
      [],
      nil,
      socket.assigns[:loading_progress]
    )

    {:noreply, assign(socket, scanning: true)}
  end

  @impl true
  def handle_event("select_drive", %{"index" => index_str}, socket) do
    index = String.to_integer(index_str)

    if socket.assigns.loading_drive == nil do
      DriveManager.load_disc(index)
    end

    {:noreply, socket}
  end

  @impl true
  def handle_event("cancel_load", _params, socket) do
    DriveManager.cancel_load()
    {:noreply, socket}
  end

  @impl true
  def handle_event("show_cancel_modal", %{"job-id" => job_id, "disc-name" => disc_name}, socket) do
    send_update(JackWeb.Components.StatusBar,
      id: "status-bar",
      show_cancel_modal: %{job_id: job_id, disc_name: disc_name}
    )

    send_update(JackWeb.Components.CancelJobModal,
      id: "cancel-job-modal",
      job_id: job_id,
      disc_name: disc_name,
      show: true
    )

    {:noreply, socket}
  end

  @impl true
  def handle_info({:state_updated, state}, socket) do
    push_status_bar(
      state.scanning,
      state.loading_drive,
      nil,
      state.scanning_progress,
      state.loading_progress
    )

    {:noreply,
     socket
     |> assign(:drives, state.drives)
     |> assign(:disc, state.disc)
     |> assign(:loading_drive, state.loading_drive)
     |> assign(:selected_drive, state.selected_drive)
     |> assign(:scanning, state.scanning)}
  end

  @impl true
  def handle_info({:rip_job_updated, job}, socket) do
    send_update(JackWeb.Components.StatusBar, id: "status-bar", job_updated: job)

    if job.status in [:failed, :cancelled] do
      Process.send_after(self(), {:dismiss_job, job.id}, 30_000)
    end

    {:noreply, socket}
  end

  @impl true
  def handle_info({:rip_job_deleted, job_id}, socket) do
    send_update(JackWeb.Components.StatusBar, id: "status-bar", job_deleted: job_id)
    {:noreply, socket}
  end

  @impl true
  def handle_info({:dismiss_job, job_id}, socket) do
    send_update(JackWeb.Components.StatusBar, id: "status-bar", job_deleted: job_id)
    {:noreply, socket}
  end

  defp push_status_bar(scanning, loading_drive, jobs, scanning_progress, loading_progress) do
    active_jobs =
      (jobs || [])
      |> Enum.filter(&(&1.status == :ripping))
      |> Enum.sort_by(&Map.get(&1, :title_progress, 0), :Desc)
      |> Enum.take(1)

    update = %{
      id: "status-bar",
      scanning: scanning,
      loading_drive: loading_drive,
      scanning_progress: scanning_progress,
      loading_progress: loading_progress
    }

    update = Map.put(update, :jobs, active_jobs)
    send_update(JackWeb.Components.StatusBar, update)
  end

  attr :drives, :map, required: true
  attr :disc, :map, default: nil
  attr :loading_drive, :integer, default: nil
  attr :selected_drive, :integer, default: nil

  defp drive_list(assigns) do
    ~H"""
    <div class="space-y-3">
      <%= for {index, drive} <- @drives |> Enum.filter(fn {_, d} -> d.status != :not_attached end) |> Enum.sort_by(fn {i, _} -> i end) do %>
        <% is_loading = @loading_drive == index %>
        <% is_selected = @selected_drive == index %>
        <% disc_loaded = (is_selected and @disc) && @disc.titles && map_size(@disc.titles) > 0 %>
        <div
          class={"card bg-base-200 cursor-pointer transition-all hover:shadow-lg #{if is_selected, do: "ring-2 ring-primary", else: ""}"}
          phx-click={if not is_loading, do: "select_drive"}
          phx-value-index={if not is_loading, do: index}
        >
          <div class="card-body p-4">
            <div class="flex items-center justify-between gap-4">
              <div class="min-w-0 flex-1">
                <h3 class="font-semibold text-lg truncate">
                  {drive.disc_name || "No Disc"}
                </h3>
                <p class="text-sm text-base-content/60 truncate">
                  {drive.drive_name || "Unknown Drive"}
                </p>
              </div>
              <div class="flex items-center gap-2 shrink-0">
                <%= if is_loading do %>
                  <span class="flex items-center gap-2">
                    <.icon name="hero-arrow-path" class="size-4 animate-spin" />
                    <span class="text-sm text-base-content/70">Loading...</span>
                  </span>
                  <button type="button" class="btn btn-ghost btn-xs" phx-click="cancel_load">
                    Cancel
                  </button>
                <% else %>
                  <.badge variant={disc_badge_variant(drive.disc_type)} size={:xs} inverse>
                    {disc_type_label(drive.disc_type)}
                  </.badge>
                  <.badge variant={drive_status_badge_variant(drive.status)} size={:xs}>
                    {status_label(drive.status)}
                  </.badge>
                <% end %>
              </div>
            </div>

            <%= if disc_loaded do %>
              <div class="mt-3 pt-3 border-t border-base-300">
                <.link navigate={~p"/ripper/#{index}"} class="btn btn-primary btn-sm">
                  <.icon name="hero-arrow-right" class="size-4 mr-1" /> View Details
                </.link>
              </div>
            <% end %>
          </div>
        </div>
      <% end %>
    </div>
    """
  end

  defp disc_badge_variant(:blu_ray), do: :primary
  defp disc_badge_variant(:dvd), do: :secondary
  defp disc_badge_variant(:cd), do: :neutral
  defp disc_badge_variant(_), do: :ghost

  defp drive_status_badge_variant(:closed), do: :success
  defp drive_status_badge_variant(:open), do: :warning
  defp drive_status_badge_variant(:empty), do: :ghost
  defp drive_status_badge_variant(:loading), do: :info
  defp drive_status_badge_variant(_), do: :ghost

  defp status_label(:closed), do: "Ready"
  defp status_label(:open), do: "Open"
  defp status_label(:empty), do: "Empty"
  defp status_label(:loading), do: "Loading"
  defp status_label(:not_attached), do: "Not Found"

  defp disc_type_label(:blu_ray), do: "Blu-ray"
  defp disc_type_label(:dvd), do: "DVD"
  defp disc_type_label(:cd), do: "CD"
  defp disc_type_label(_), do: "Unknown"
end
