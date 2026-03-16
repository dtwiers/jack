defmodule JackWeb.RipperLive do
  use JackWeb, :live_view

  alias Jack.Makemkvcon.DriveManager

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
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
            selected_drive={@selected_drive}
            loading_drive={@loading_drive}
          />
        </div>

        <div :if={@selected_drive != nil and @disc} class="space-y-4">
          <.disc_info disc={@disc} />
        </div>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    DriveManager.subscribe()

    state = DriveManager.get_state()

    {:ok,
     socket
     |> assign(:drive_manager, DriveManager)
     |> assign(:drives, state.drives)
     |> assign(:disc, state.disc)
     |> assign(:loading_drive, state.loading_drive)
     |> assign(:selected_drive, state.selected_drive)
     |> assign(:scanning, false)}
  end

  @impl true
  def handle_event("scan_drives", _params, socket) do
    manager = socket.assigns.drive_manager
    manager.scan_drives()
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
    manager = socket.assigns.drive_manager
    manager.cancel_load()
    {:noreply, socket}
  end

  @impl true
  def handle_info({:state_updated, state}, socket) do
    {:noreply,
     socket
     |> assign(:drives, state.drives)
     |> assign(:disc, state.disc)
     |> assign(:loading_drive, state.loading_drive)
     |> assign(:selected_drive, state.selected_drive)
     |> assign(:scanning, false)}
  end

  attr :drives, :map, required: true
  attr :selected_drive, :integer, default: nil
  attr :loading_drive, :integer, default: nil

  defp drive_list(assigns) do
    ~H"""
    <div class="space-y-3">
      <%= for {index, drive} <- @drives |> Enum.filter(fn {_, d} -> d.status != :not_attached end) |> Enum.sort_by(fn {i, _} -> i end) do %>
        <% is_loading = @loading_drive == index %>
        <% is_selected = @selected_drive == index %>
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
                  <span class={"badge #{disc_badge_color(drive.disc_type)}"}>
                    {disc_type_label(drive.disc_type)}
                  </span>
                  <span class={"badge badge-ghost #{status_text_color(drive.status)}"}>
                    {status_label(drive.status)}
                  </span>
                <% end %>
              </div>
            </div>
          </div>
        </div>
      <% end %>
    </div>
    """
  end

  defp disc_badge_color(:blu_ray), do: "badge-primary"
  defp disc_badge_color(:dvd), do: "badge-secondary"
  defp disc_badge_color(:cd), do: "badge-accent"
  defp disc_badge_color(_), do: "badge-ghost"

  defp status_text_color(:closed), do: "text-success"
  defp status_text_color(:open), do: "text-warning"
  defp status_text_color(:empty), do: "text-base-content/50"
  defp status_text_color(:loading), do: "text-info"
  defp status_text_color(_), do: "text-base-content/50"

  defp status_label(:closed), do: "Ready"
  defp status_label(:open), do: "Open"
  defp status_label(:empty), do: "Empty"
  defp status_label(:loading), do: "Loading"
  defp status_label(:not_attached), do: "Not Found"

  defp disc_type_label(:blu_ray), do: "Blu-ray"
  defp disc_type_label(:dvd), do: "DVD"
  defp disc_type_label(:cd), do: "CD"
  defp disc_type_label(_), do: "Unknown"

  attr :disc, :map, required: true

  defp disc_info(assigns) do
    ~H"""
    <div class="card bg-base-200">
      <div class="card-body">
        <h2 class="card-title">
          <.icon name="hero-circle-stack" class="size-5" />
          {@disc.disc_name || "Unknown Disc"}
        </h2>

        <div class="grid gap-2 text-sm">
          <div class="flex gap-2">
            <span class="text-base-content/60">Type:</span>
            <span>{@disc.disc_type}</span>
          </div>
          <div :if={@disc.volume_name} class="flex gap-2">
            <span class="text-base-content/60">Volume:</span>
            <span>{@disc.volume_name}</span>
          </div>
          <div :if={@disc.title_count} class="flex gap-2">
            <span class="text-base-content/60">Titles:</span>
            <span>{@disc.title_count}</span>
          </div>
        </div>

        <div :if={@disc.titles && map_size(@disc.titles) > 0} class="mt-4">
          <h3 class="font-semibold mb-2">Titles</h3>
          <div class="overflow-x-auto">
            <table class="table table-sm">
              <thead>
                <tr>
                  <th>#</th>
                  <th>Name</th>
                  <th>Duration</th>
                  <th>Size</th>
                </tr>
              </thead>
              <tbody>
                <%= for {index, title} <- Enum.sort_by(@disc.titles, fn {i, _} -> i end) do %>
                  <tr>
                    <td>{index}</td>
                    <td>{title.name || "Untitled"}</td>
                    <td>{title.duration || "-"}</td>
                    <td>{format_size(title.size_bytes)}</td>
                  </tr>
                <% end %>
              </tbody>
            </table>
          </div>
        </div>
      </div>
    </div>
    """
  end

  defp format_size(nil), do: "-"
  defp format_size(bytes) when bytes < 1_048_576, do: "#{div(bytes, 1024)} KB"

  defp format_size(bytes) when bytes < 1_073_741_824,
    do: "#{Float.round(bytes / 1_048_576, 1)} MB"

  defp format_size(bytes), do: "#{Float.round(bytes / 1_073_741_824, 1)} GB"
end
