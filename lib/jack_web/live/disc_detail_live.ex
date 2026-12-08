defmodule JackWeb.DiscDetailLive do
  use JackWeb, :live_view

  use JackWeb.CoreComponents

  alias Jack.MasterStatus
  alias Jack.Media
  alias Jack.Media.RipFingerprint
  alias Jack.Ripper.Coordinator
  alias Jack.Ripper.State.{Disc, Title}
  alias Phoenix.PubSub

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_scope={@current_scope}
      socket={@socket}
      current_path={@current_path}
    >
      <div :if={@disc} class="space-y-6">
        <.card sticky level={3} class="z-50 shadow-md">
          <div class="flex flex-row justify-between mb-4">
            <div class="flex flex-col">
              <h3 class="font-sans text-base-content/70 text-sm">Disc</h3>
              <h2 class="font-sans font-semibold text-lg leading-none">{@disc.name}</h2>
            </div>
            <div class="flex flex-row gap-2">
              <.disc_badge disc_type={@disc.disc_type} />
            </div>
          </div>
        </.card>
        <.titles_list
          titles={@disc.titles}
          existing_rips={@existing_rips}
          selected_indexes={@selected_indexes}
          selection_form={@selection_form}
          info_scanning?={@info_scanning?}
        />
      </div>
    </Layouts.app>
    """
  end

  defp disc_badge(%{disc_type: :blu_ray} = assigns) do
    ~H"""
    <.badge variant={:primary}>
      BLU-RAY
    </.badge>
    """
  end

  defp disc_badge(%{disc_type: :dvd} = assigns) do
    ~H"""
    <.badge variant={:secondary}>
      DVD
    </.badge>
    """
  end

  defp disc_badge(%{disc_type: :cd} = assigns) do
    ~H"""
    <.badge variant={:info}>
      CD
    </.badge>
    """
  end

  defp disc_badge(%{disc_type: :unknown} = assigns) do
    ~H"""
    <.badge variant={:neutral}>
      UNKNOWN DISC TYPE
    </.badge>
    """
  end

  attr :titles, :map, required: true
  attr :existing_rips, :map, required: true
  attr :selected_indexes, :any, required: true
  attr :selection_form, :any, required: true
  attr :info_scanning?, :boolean, default: false

  defp titles_list(%{titles: titles} = assigns) when titles == %{} do
    ~H"""
    <.card>
      <div class="flex flex-row justify-between items-center">
        No titles found.
        <.button
          id="scan-for-titles"
          type="button"
          color={:primary}
          icon_right={if(@info_scanning?, do: "", else: "hero-chevron-right")}
          disabled={@info_scanning?}
          loading?={@info_scanning?}
          phx-click="start_info"
        >
          Scan for titles
        </.button>
      </div>
    </.card>
    """
  end

  defp titles_list(assigns) do
    ~H"""
    <div class="flex flex-col gap-4 mt-4">
      <div class="flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-base-300 bg-base-100 p-4">
        <div class="flex flex-wrap items-center gap-x-5 gap-y-1 text-sm">
          <span id="rip-selected-count" class="font-semibold">
            {MapSet.size(@selected_indexes)} selected
          </span>
          <span class="text-base-content/65">
            Estimated size:
            <span id="rip-selected-size">{selected_size_label(@titles, @selected_indexes)}</span>
          </span>
        </div>
        <div class="flex flex-wrap items-center gap-2">
          <.button
            id="select-all-titles"
            type="button"
            variant={:outline}
            phx-click="select_all_titles"
          >
            Select All
          </.button>
          <.button
            id="clear-title-selection"
            type="button"
            variant={:ghost}
            phx-click="clear_title_selection"
          >
            Clear
          </.button>
        </div>
      </div>

      <.form
        for={@selection_form}
        id="rip-title-selection"
        phx-change="update_selection"
        phx-submit="queue_selected"
        class="space-y-4"
      >
        <div :for={{idx, title} <- ordered_titles(@titles)} id={"rip-title-card-#{idx}"}>
          <.card>
            <% video_streams = title.streams |> Enum.filter(&(&1.track_type == :video)) %>
            <% existing_rip = Map.get(@existing_rips, idx) %>
            <h2 class="font-sans text-lg text-primary">
              Title {idx} &bull; {title.attributes[:chapter_count] || 1} Chapters &bull; {title.attributes[
                :size_human
              ]}
            </h2>
            <div class="flex flex-col gap-1">
              <div class="flex flex-row gap-2 items-center">
                <.icon
                  name="hero-numbered-list"
                  class="shrink-0 -mt-[2px] size-4 text-base-content/50"
                />
                <div class="inline-block max-w-full overflow-x-auto">{title.segment_map}</div>
              </div>
              <div class="flex flex-row flex-wrap gap-2">
                <.icon_slot content={title.duration} icon="hero-clock" />
                <.icon_slot content={title.source_file} icon="hero-document" />
                <.video_streams streams={video_streams} />
              </div>
            </div>
            <div class="cta-container flex flex-row justify-end gap-2">
              <.input
                :if={is_nil(existing_rip)}
                type="checkbox"
                id={"rip-title-checkbox-#{idx}"}
                name={"selection[title_indexes][#{idx}]"}
                label={"Select title #{idx}"}
                checked={MapSet.member?(@selected_indexes, idx)}
              />
              <.link
                :if={existing_rip}
                id={"rip-title-existing-#{idx}"}
                navigate={~p"/rips/#{existing_rip.id}"}
                class="btn btn-outline btn-primary"
              >
                Open Existing Rip
              </.link>
            </div>
          </.card>
        </div>

        <div class="flex justify-end">
          <.button
            id="rip-selected"
            type="submit"
            color={:primary}
            icon_right="hero-chevron-right"
            disabled={MapSet.size(@selected_indexes) == 0}
            phx-disable-with="Queueing..."
          >
            Rip Selected
          </.button>
        </div>
      </.form>
    </div>
    """
  end

  @impl true
  def mount(%{"drive_index" => drive_index_str}, _session, socket) do
    if connected?(socket) do
      PubSub.subscribe(Jack.PubSub, "master_state")
      Media.subscribe_rips(socket.assigns.current_scope)
    end

    state = MasterStatus.get_state()
    drive_index = String.to_integer(drive_index_str)
    disc = get_disc(state, drive_index)

    if is_nil(disc) do
      {:ok,
       socket
       |> put_flash(:error, "Disc not found")
       |> push_navigate(to: ~p"/ripper")}
    else
      {:ok,
       socket
       |> assign(
         drive_index: drive_index,
         disc: disc,
         existing_rips: Media.rip_conflicts_for_disc(socket.assigns.current_scope, disc),
         scan_fingerprints: disc_fingerprints(disc),
         selected_indexes: MapSet.new(),
         selection_form: to_form(%{}, as: :selection),
         info_scanning?: info_scanning?(state, drive_index)
       )}
    end
  end

  defp get_disc(state, drive_index) do
    case Enum.find(state.ripper_state.system.drives || [], &(&1.index == drive_index)) do
      nil -> nil
      drive -> drive.disc
    end
  end

  @impl true
  def handle_event("select_all_titles", _params, socket) do
    indexes = eligible_title_indexes(socket.assigns.disc, socket.assigns.existing_rips)
    {:noreply, assign(socket, :selected_indexes, MapSet.new(indexes))}
  end

  def handle_event("clear_title_selection", _params, socket) do
    {:noreply, assign(socket, :selected_indexes, MapSet.new())}
  end

  def handle_event("update_selection", params, socket) do
    case parse_selection(params, socket.assigns.disc, socket.assigns.existing_rips) do
      {:ok, selected_indexes} ->
        {:noreply, assign(socket, :selected_indexes, selected_indexes)}

      {:error, _reason} ->
        {:noreply,
         socket
         |> assign(:selected_indexes, MapSet.new())
         |> put_flash(:error, "The title selection is invalid")}
    end
  end

  def handle_event("start_info", _, socket) do
    drive_index = socket.assigns.drive_index

    Coordinator.info(drive_index)
    |> Task.ignore()

    {:noreply, socket}
  end

  def handle_event("queue_selected", params, socket) do
    drive_index = socket.assigns.drive_index
    state = MasterStatus.get_state()

    case get_disc(state, drive_index) do
      nil ->
        {:noreply,
         socket
         |> put_flash(:error, "Disc no longer available")
         |> push_navigate(to: ~p"/ripper")}

      disc ->
        fingerprints = disc_fingerprints(disc)
        stale_scan? = fingerprints != socket.assigns.scan_fingerprints
        conflicts = Media.rip_conflicts_for_disc(socket.assigns.current_scope, disc)

        socket =
          assign_current_disc(socket, state, disc, conflicts, socket.assigns.selected_indexes)

        if stale_scan? do
          {:noreply,
           socket
           |> assign_current_disc(state, disc, conflicts, MapSet.new())
           |> put_flash(:error, "Disc scan changed; select titles again")}
        else
          submit_selection(params, socket, disc, conflicts)
        end
    end
  end

  defp submit_selection(params, socket, disc, conflicts) do
    case parse_selection(params, disc, conflicts) do
      {:ok, selected_indexes} when selected_indexes != socket.assigns.selected_indexes ->
        {:noreply,
         socket
         |> assign(:selected_indexes, MapSet.new())
         |> put_flash(:error, "The title selection is invalid or stale")}

      {:ok, selected_indexes} ->
        if MapSet.size(selected_indexes) == 0 do
          {:noreply,
           socket
           |> assign(:selected_indexes, MapSet.new())
           |> put_flash(:error, "Select at least one title")}
        else
          queue_selected_indexes(socket, disc, selected_indexes)
        end

      {:error, {:existing_rip, rip}} ->
        {:noreply, push_navigate(socket, to: ~p"/rips/#{rip.id}")}

      {:error, _reason} ->
        {:noreply,
         socket
         |> assign(:selected_indexes, MapSet.new())
         |> put_flash(:error, "The title selection is invalid or stale")}
    end
  end

  defp queue_selected_indexes(socket, disc, selected_indexes) do
    indexes = selected_indexes |> MapSet.to_list() |> Enum.sort()

    case Media.create_rip_submission(
           socket.assigns.current_scope,
           disc,
           socket.assigns.drive_index,
           indexes
         ) do
      {:ok, rips} ->
        [first_rip | _] = rips

        {:noreply,
         socket
         |> put_flash(:info, "Queued #{length(rips)} titles")
         |> push_navigate(to: ~p"/ripper/identify?type=new_rip&id=#{first_rip.id}")}

      {:error, {:existing_rip, rip}} ->
        {:noreply, push_navigate(socket, to: ~p"/rips/#{rip.id}")}

      {:error, _reason} ->
        {:noreply,
         socket
         |> assign(:selected_indexes, MapSet.new())
         |> put_flash(:error, "Could not queue the selected titles")}
    end
  end

  @impl true
  def handle_info(%MasterStatus{} = state, socket) do
    case get_disc(state, socket.assigns.drive_index) do
      nil ->
        {:noreply,
         socket
         |> put_flash(:error, "Disc no longer available")
         |> push_navigate(to: ~p"/ripper")}

      disc ->
        conflicts = Media.rip_conflicts_for_disc(socket.assigns.current_scope, disc)
        fingerprints = disc_fingerprints(disc)

        selected_indexes =
          if fingerprints == socket.assigns.scan_fingerprints do
            MapSet.difference(socket.assigns.selected_indexes, MapSet.new(Map.keys(conflicts)))
          else
            MapSet.new()
          end

        {:noreply, assign_current_disc(socket, state, disc, conflicts, selected_indexes)}
    end
  end

  def handle_info({event, _rip}, socket) when event in [:created, :updated, :deleted] do
    conflicts = Media.rip_conflicts_for_disc(socket.assigns.current_scope, socket.assigns.disc)

    selected_indexes =
      MapSet.difference(socket.assigns.selected_indexes, MapSet.new(Map.keys(conflicts)))

    {:noreply,
     socket
     |> assign(:existing_rips, conflicts)
     |> assign(:selected_indexes, selected_indexes)}
  end

  defp assign_current_disc(socket, state, disc, conflicts, selected_indexes) do
    assign(socket,
      disc: disc,
      existing_rips: conflicts,
      scan_fingerprints: disc_fingerprints(disc),
      selected_indexes: selected_indexes,
      info_scanning?: info_scanning?(state, socket.assigns.drive_index)
    )
  end

  defp disc_fingerprints(%Disc{} = disc) do
    Enum.reduce(disc.titles, %{}, fn
      {index, %Title{index: index} = title}, fingerprints
      when is_integer(index) and index >= 0 ->
        Map.put(fingerprints, index, RipFingerprint.from_disc_title(disc, title).fingerprint)

      _title, fingerprints ->
        fingerprints
    end)
  end

  defp eligible_title_indexes(%Disc{} = disc, existing_rips) do
    disc.titles
    |> Enum.flat_map(fn
      {index, %Title{index: index}} when is_integer(index) and index >= 0 ->
        if Map.has_key?(existing_rips, index), do: [], else: [index]

      _ ->
        []
    end)
    |> Enum.sort()
  end

  defp parse_selection(%{"selection" => %{"title_indexes" => indexes}}, disc, conflicts)
       when is_map(indexes) do
    eligible = MapSet.new(eligible_title_indexes(disc, conflicts))

    Enum.reduce_while(indexes, {:ok, MapSet.new()}, fn entry, selection ->
      parse_selection_entry(entry, selection, eligible, conflicts)
    end)
  end

  defp parse_selection(_params, _disc, _conflicts), do: {:error, :invalid_selection}

  defp parse_selection_entry(
         {<<"_unused_", _index::binary>>, ""},
         selection,
         _eligible,
         _conflicts
       ),
       do: {:cont, selection}

  defp parse_selection_entry({raw_index, value}, {:ok, selected}, eligible, conflicts) do
    case parse_title_index(raw_index) do
      {:ok, index} -> selection_entry_result(index, value, selected, eligible, conflicts)
      :error -> {:halt, {:error, :invalid_selection}}
    end
  end

  defp selection_entry_result(index, value, selected, eligible, conflicts) do
    cond do
      Map.has_key?(conflicts, index) and value == "true" ->
        {:halt, {:error, {:existing_rip, Map.fetch!(conflicts, index)}}}

      not MapSet.member?(eligible, index) ->
        {:halt, {:error, :invalid_selection}}

      value == "true" ->
        {:cont, {:ok, MapSet.put(selected, index)}}

      value == "false" ->
        {:cont, {:ok, selected}}

      true ->
        {:halt, {:error, :invalid_selection}}
    end
  end

  defp parse_title_index(raw_index) when is_binary(raw_index) do
    case Integer.parse(raw_index) do
      {index, ""} when index >= 0 -> {:ok, index}
      _ -> :error
    end
  end

  defp parse_title_index(_raw_index), do: :error

  defp selected_size_label(titles, selected_indexes) do
    case Enum.reduce_while(selected_indexes, 0, &accumulate_selected_size(titles, &1, &2)) do
      :unknown -> "Unknown"
      bytes -> format_size_bytes(bytes)
    end
  end

  defp accumulate_selected_size(titles, index, total) do
    case Map.get(titles, index) do
      %Title{size_bytes: size} when is_integer(size) -> {:cont, total + size}
      _ -> {:halt, :unknown}
    end
  end

  defp format_size_bytes(bytes) when bytes < 1024, do: "#{bytes} B"

  defp format_size_bytes(bytes),
    do: format_scaled_size(bytes / 1024, "KiB", ["MiB", "GiB", "TiB"])

  defp format_scaled_size(value, _unit, [next | rest]) when value >= 1024,
    do: format_scaled_size(value / 1024, next, rest)

  defp format_scaled_size(value, unit, _rest), do: "#{Float.round(value, 1)} #{unit}"

  defp ordered_titles(titles), do: Enum.sort_by(titles, &elem(&1, 0))

  defp info_scanning?(state, drive_index) do
    match?(
      %{drive_index: ^drive_index, status: :running},
      MasterStatus.active_ripper_operation(state, :info)
    )
  end

  attr :content, :string, required: false, default: nil
  attr :icon, :string, required: true

  slot :inner_block, required: false

  defp icon_slot(assigns) do
    ~H"""
    <div
      :if={@content not in [nil, ""] || @inner_block != []}
      class="text-md flex items-center align-middle gap-x-1 h-5"
    >
      <.icon name={@icon} class="size-4 text-base-content/50 pt-1" />
      {@content}
      {render_slot(@inner_block)}
    </div>
    """
  end

  defp video_streams(assigns) do
    ~H"""
    <%= for stream <- @streams do %>
      <% summary = video_summary(stream) %>
      <.icon_slot icon="hero-arrows-pointing-out" content={summary[:resolution]} />
      <.icon_slot content={summary[:codec]} icon="hero-code-bracket" />
      <.icon_slot content={summary[:hdr]} icon="hero-tv" />
      <.icon_slot content={summary[:frame_rate]} icon="hero-film" />
    <% end %>
    """
  end

  defp video_codec_family(%{codec_id: codec_id, codec_name: codec_name}) do
    case codec_id do
      "V_MPEGH/ISO/HEVC" -> "HEVC"
      "V_MPEG4/ISO/AVC" -> "AVC (MPEG4)"
      "V_MS/VFW/WVC1" -> "VC-1"
      "V_MPEG2" -> "MPEG-2"
      "V_AV1" -> "AV1"
      _ -> codec_name || codec_id || "Unknown"
    end
  end

  defp video_dynamic_range_label(%{codec_description: desc}) when is_binary(desc) do
    cond do
      String.contains?(desc, "dvhe") -> "Dolby Vision"
      String.contains?(desc, "HDR10+") -> "HDR10+"
      String.contains?(desc, "HDR10") -> "HDR10"
      true -> nil
    end
  end

  defp video_dynamic_range_label(_), do: nil

  defp video_frame_rate_label(%{attributes: %{frame_rate: rate}}) when is_binary(rate) do
    case Float.parse(rate) do
      {number, _} -> "#{number} fps"
      :error -> nil
    end
  end

  defp video_frame_rate_label(_stream), do: nil

  defp video_summary(stream) do
    [
      resolution: stream.attributes[:resolution],
      codec: video_codec_family(stream),
      hdr: video_dynamic_range_label(stream),
      frame_rate: video_frame_rate_label(stream)
    ]
    |> Keyword.reject(fn {_key, val} -> val in [nil, ""] end)
  end
end
