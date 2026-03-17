defmodule JackWeb.DiscDetailLive do
  use JackWeb, :live_view

  alias Jack.Makemkvcon.{DriveManager, RipManager}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.ripper_app flash={@flash} current_scope={@current_scope}>
      <div class="space-y-6">
        <div class="flex items-center gap-4">
          <.link navigate={~p"/ripper"} class="btn btn-ghost btn-sm">
            <.icon name="hero-arrow-left" class="size-4" /> Back to Drives
          </.link>
        </div>

        <div :if={@disc == nil} class="text-center py-12">
          <.icon name="hero-exclamation-triangle" class="size-12 mx-auto mb-4 text-warning" />
          <p class="text-lg font-medium">Disc not loaded</p>
          <p class="text-base-content/70 mt-2">
            Please select a drive from the <.link navigate={~p"/ripper"} class="link">drive list</.link>.
          </p>
        </div>

        <div :if={@disc != nil}>
          <.disc_header disc={@disc} drive_index={@drive_index} />

          <div :if={@disc.titles && map_size(@disc.titles) > 0} class="mt-6">
            <div class="flex items-center justify-between mb-4">
              <h3 class="text-lg font-semibold">Titles</h3>
              <div class="flex items-center gap-2 flex-wrap">
                <span class="text-sm text-base-content/70">
                  {@selected_titles |> MapSet.size()} of {map_size(@disc.titles)} selected
                </span>
                <.button
                  type="button"
                  variant="ghost"
                  size="sm"
                  phx-click="toggle_all_titles"
                >
                  {if MapSet.equal?(@selected_titles, @disc.titles |> Map.keys() |> MapSet.new()),
                    do: "Deselect All",
                    else: "Select All"}
                </.button>
                <.button
                  type="button"
                  variant="ghost"
                  size="sm"
                  phx-click="toggle_expand_all"
                >
                  {if MapSet.equal?(@expanded_titles, @disc.titles |> Map.keys() |> MapSet.new()),
                    do: "Collapse All",
                    else: "Expand All"}
                </.button>
                <.button
                  phx-click="start_rip"
                  disabled={MapSet.size(@selected_titles) == 0}
                >
                  <.icon name="hero-play" class="size-4 mr-2" /> Start Rip
                </.button>
              </div>
            </div>

            <.titles_list
              titles={@disc.titles}
              selected_titles={@selected_titles}
              expanded_titles={@expanded_titles}
            />
          </div>
        </div>
      </div>
    </Layouts.ripper_app>
    """
  end

  @impl true
  def mount(%{"drive_index" => drive_index_str}, _session, socket) do
    DriveManager.subscribe()
    RipManager.subscribe()

    drive_index = String.to_integer(drive_index_str)
    state = DriveManager.get_state()
    jobs = RipManager.get_jobs()

    push_status_bar(state.scanning, state.loading_drive, jobs)

    disc =
      if state.selected_drive == drive_index do
        state.disc
      else
        nil
      end

    {:ok,
     socket
     |> assign(:drive_index, drive_index)
     |> assign(:disc, disc)
     |> assign(:selected_titles, MapSet.new())
     |> assign(:expanded_titles, MapSet.new())}
  end

  @impl true
  def handle_event("toggle_title", %{"index" => index_str}, socket) do
    index = String.to_integer(index_str)
    selected_titles = socket.assigns.selected_titles

    new_selected =
      if MapSet.member?(selected_titles, index) do
        MapSet.delete(selected_titles, index)
      else
        MapSet.put(selected_titles, index)
      end

    {:noreply, assign(socket, :selected_titles, new_selected)}
  end

  @impl true
  def handle_event("toggle_all_titles", _params, socket) do
    disc = socket.assigns.disc
    selected_titles = socket.assigns.selected_titles
    all_indices = disc.titles |> Map.keys() |> MapSet.new()

    new_selected =
      if MapSet.equal?(selected_titles, all_indices) do
        MapSet.new()
      else
        all_indices
      end

    {:noreply, assign(socket, :selected_titles, new_selected)}
  end

  @impl true
  def handle_event("toggle_expand", %{"index" => index_str}, socket) do
    index = String.to_integer(index_str)
    expanded_titles = socket.assigns.expanded_titles

    new_expanded =
      if MapSet.member?(expanded_titles, index) do
        MapSet.delete(expanded_titles, index)
      else
        MapSet.put(expanded_titles, index)
      end

    {:noreply, assign(socket, :expanded_titles, new_expanded)}
  end

  @impl true
  def handle_event("toggle_expand_all", _params, socket) do
    disc = socket.assigns.disc
    expanded_titles = socket.assigns.expanded_titles
    all_indices = disc.titles |> Map.keys() |> MapSet.new()

    new_expanded =
      if MapSet.equal?(expanded_titles, all_indices) do
        MapSet.new()
      else
        all_indices
      end

    {:noreply, assign(socket, :expanded_titles, new_expanded)}
  end

  @impl true
  def handle_event("start_rip", _params, socket) do
    %{
      disc: disc,
      selected_titles: selected_titles,
      drive_index: drive_index,
      current_scope: scope
    } = socket.assigns

    if MapSet.size(selected_titles) == 0 do
      {:noreply, put_flash(socket, :error, "Please select at least one title")}
    else
      base_path = Application.get_env(:jack, :rip_output_dir, "/tmp/rips")
      disc_name = disc.disc_name || "unknown_disc"
      timestamp = DateTime.utc_now() |> Calendar.strftime("%Y%m%d_%H%M%S")
      safe_name = disc_name |> String.replace(~r/[^\w\s-]/, "") |> String.replace(~r/\s+/, "_")
      output_path = Path.join([base_path, safe_name <> "_" <> timestamp])

      titles_list = selected_titles |> MapSet.to_list() |> Enum.sort()

      title_sizes =
        Enum.into(titles_list, %{}, fn idx ->
          title = disc.titles[idx]
          {idx, if(title, do: title.size_bytes, else: 0)}
        end)

      case RipManager.start_rip(
             scope,
             drive_index,
             disc_name,
             titles_list,
             output_path,
             title_sizes
           ) do
        {:ok, _job_id} ->
          {:noreply,
           socket
           |> put_flash(:info, "Rip started! #{length(titles_list)} title(s) queued.")
           |> push_navigate(to: ~p"/rips")}

        {:error, changeset} ->
          {:noreply,
           put_flash(socket, :error, "Failed to create rip: #{inspect(changeset.errors)}")}
      end
    end
  end

  @impl true
  def handle_info({:state_updated, state}, socket) do
    push_status_bar(state.scanning, state.loading_drive, nil)

    disc =
      if state.selected_drive == socket.assigns.drive_index do
        state.disc
      else
        nil
      end

    {:noreply, assign(socket, :disc, disc)}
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

  defp push_status_bar(scanning, loading_drive, jobs) do
    update = %{id: "status-bar", scanning: scanning, loading_drive: loading_drive}
    update = if jobs, do: Map.put(update, :jobs, jobs), else: update
    send_update(JackWeb.Components.StatusBar, update)
  end

  attr :disc, :map, required: true
  attr :drive_index, :integer, required: true

  defp disc_header(assigns) do
    ~H"""
    <div class="card bg-base-200">
      <div class="card-body">
        <h2 class="card-title">
          <.icon name="hero-circle-stack" class="size-5" />
          {@disc.disc_name || "Unknown Disc"}
        </h2>

        <div class="grid grid-cols-2 md:grid-cols-4 gap-4 mt-2">
          <div>
            <div class="text-sm text-base-content/60">Type</div>
            <div class="font-medium">{@disc.disc_type}</div>
          </div>
          <div :if={@disc.volume_name}>
            <div class="text-sm text-base-content/60">Volume</div>
            <div class="font-medium">{@disc.volume_name}</div>
          </div>
          <div :if={@disc.title_count}>
            <div class="text-sm text-base-content/60">Titles</div>
            <div class="font-medium">{@disc.title_count}</div>
          </div>
          <div>
            <div class="text-sm text-base-content/60">Drive</div>
            <div class="font-medium">Drive {@drive_index}</div>
          </div>
        </div>
      </div>
    </div>
    """
  end

  attr :titles, :map, required: true
  attr :selected_titles, :map, required: true
  attr :expanded_titles, :map, required: true

  defp titles_list(assigns) do
    ~H"""
    <div class="space-y-3">
      <% sorted_titles = @titles |> Enum.sort_by(fn {_i, t} -> -(t.size_bytes || 0) end) %>
      <%= for {index, title} <- sorted_titles do %>
        <% is_selected = MapSet.member?(@selected_titles, index) %>
        <% is_expanded = MapSet.member?(@expanded_titles, index) %>
        <div class="card bg-base-200">
          <div class="card-body p-4">
            <div class="flex items-center gap-4">
              <label
                class="cursor-pointer flex items-center"
                phx-click="toggle_title"
                phx-value-index={index}
              >
                <input
                  type="checkbox"
                  checked={is_selected}
                  class="checkbox checkbox-primary"
                  onclick="event.preventDefault()"
                />
              </label>

              <div
                class="flex-1 min-w-0 cursor-pointer"
                phx-click="toggle_title"
                phx-value-index={index}
              >
                <div class="flex items-center gap-2 flex-wrap">
                  <.badge variant={:ghost} size={:sm}>#{index}</.badge>
                  <span class="font-medium truncate">{title.name || "Untitled"}</span>
                </div>
                <div class="text-sm text-base-content/60 mt-1 flex gap-4 flex-wrap">
                  <span>{title.duration || "-"}</span>
                  <span>{format_size(title.size_bytes)}</span>
                  <span :if={title.source_file} class="truncate max-w-xs" title={title.source_file}>
                    MPLS: {Path.basename(title.source_file)}
                  </span>
                </div>
              </div>

              <.button
                type="button"
                variant="ghost"
                size="sm"
                circle
                phx-click="toggle_expand"
                phx-value-index={index}
                onclick="event.preventDefault()"
              >
                <.icon
                  name={if is_expanded, do: "hero-chevron-up", else: "hero-chevron-down"}
                  class="size-4"
                />
              </.button>
            </div>
          </div>

          <div :if={is_expanded} class="border-t border-base-300 p-4">
            <.title_details title={title} index={index} />
          </div>
        </div>
      <% end %>
    </div>
    """
  end

  attr :title, :map, required: true
  attr :index, :integer, required: true

  defp title_details(assigns) do
    ~H"""
    <div class="space-y-4">
      <div :if={@title.source_file}>
        <div class="text-sm font-medium text-base-content/70">Source File</div>
        <div class="text-sm font-mono">{@title.source_file}</div>
      </div>

      <div :if={@title.segment_map}>
        <div class="text-sm font-medium text-base-content/70">Segment Map</div>
        <div class="text-sm font-mono">{@title.segment_map}</div>
      </div>

      <div :if={@title.streams && length(@title.streams) > 0}>
        <.streams_list streams={@title.streams} />
      </div>
    </div>
    """
  end

  attr :streams, :list, required: true

  defp streams_list(assigns) do
    ~H"""
    <div class="space-y-3">
      <.streams_section
        streams={@streams}
        type={:video}
        title="Video"
        icon="hero-film"
      />
      <.streams_section
        streams={@streams}
        type={:audio}
        title="Audio"
        icon="hero-speaker-wave"
      />
      <.streams_section
        streams={@streams}
        type={:subtitles}
        title="Subtitles"
        icon="hero-language"
      />
    </div>
    """
  end

  attr :streams, :list, required: true
  attr :type, :atom, required: true
  attr :title, :string, required: true
  attr :icon, :string, required: true

  defp streams_section(assigns) do
    filtered = Enum.filter(assigns.streams, fn s -> s.track_type == assigns.type end)

    assigns = assign(assigns, :filtered_streams, filtered)

    ~H"""
    <div :if={length(@filtered_streams) > 0}>
      <div class="text-sm font-medium text-base-content/70 mb-2">
        <.icon name={@icon} class="size-4 inline mr-1" />
        {@title} ({length(@filtered_streams)})
      </div>
      <div class="overflow-x-auto">
        <table class="table table-sm">
          <thead>
            <tr>
              <th class="w-12">#</th>
              <th>Codec</th>
              <th>Language</th>
              <th>Description</th>
            </tr>
          </thead>
          <tbody>
            <%= for stream <- @filtered_streams do %>
              <tr>
                <td>{stream.stream_index}</td>
                <td>{stream.codec_name || stream.codec_id || "-"}</td>
                <td>{stream.language_name || stream.language_code || "-"}</td>
                <td class="truncate max-w-xs" title={stream.description}>
                  {stream.description || "-"}
                </td>
              </tr>
            <% end %>
          </tbody>
        </table>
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
