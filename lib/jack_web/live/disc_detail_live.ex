defmodule JackWeb.DiscDetailLive do
  use JackWeb, :live_view

  use JackWeb.CoreComponents

  alias Jack.MasterStatus
  alias Jack.Media
  alias Jack.Ripper.Coordinator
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
        <.titles_list titles={@disc.titles} />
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

  defp titles_list(%{titles: titles} = assigns) when titles == %{} do
    ~H"""
    <.card>
      <div class="flex flex-row justify-between items-center">
        No titles found.
        <.button
          type="button"
          color={:primary}
          icon_right="hero-chevron-right"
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
      <.card :for={{idx, title} <- @titles}>
        <% video_streams = title.streams |> Enum.filter(&(&1.track_type == :video)) %>
        <% audio_streams = title.streams |> Enum.filter(&(&1.track_type == :audio)) %>
        <% subti_streams = title.streams |> Enum.filter(&(&1.track_type == :subtitles)) %>
        <h2 class="font-sans text-lg text-primary">
          Title {idx} &bull; {title.attributes[:chapter_count] || 1} Chapters &bull; {title.attributes[
            :size_human
          ]}
        </h2>
        <div class="flex flex-col gap-1">
          <div class="flex flex-row gap-2 items-center">
            <.icon name="hero-numbered-list" class="shrink-0 -mt-[2px] size-4 text-base-content/50" />
            <div class="inline-block max-w-full overflow-x-auto">{title.segment_map}</div>
          </div>
          <div class="flex flex-row flex-wrap gap-2">
            <.icon_slot content={title.duration} icon="hero-clock" />
            <.icon_slot content={title.source_file} icon="hero-document" />
            <.video_streams streams={video_streams} />
          </div>
          <.audio_streams streams={audio_streams} />
          <.subtitle_streams streams={subti_streams} />
        </div>
        <div class="cta-container flex flex-row justify-end gap-2">
          <.button variant={:ghost} color={:neutral} icon="hero-information-circle">
            More Info
          </.button>
          <.button
            variant={:default}
            color={:primary}
            icon_right="hero-chevron-right"
            phx-click="create_rip_job"
            phx-value-title-index={idx}
          >
            Rip
          </.button>
        </div>
      </.card>
    </div>
    """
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

  defp audio_streams(assigns) do
    ~H"""
    """
  end

  defp subtitle_streams(assigns) do
    ~H"""
    """
  end

  @impl true
  def mount(%{"drive_index" => drive_index_str}, _session, socket) do
    PubSub.subscribe(Jack.PubSub, "master_state")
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
         state: state,
         scanning_ref: nil,
         drive_index: drive_index,
         disc: disc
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
  def handle_event("create_rip_job", %{"title-index" => title_index_str}, socket) do
    title_index = String.to_integer(title_index_str)
    disc = socket.assigns.disc
    title = Map.get(disc.titles, title_index)

    if title do
      case Media.create_rip_from_disc_title(
             socket.assigns.current_scope,
             disc.name,
             socket.assigns.drive_index,
             title
           ) do
        {:ok, rip} ->
          {:noreply,
           socket
           |> push_navigate(to: ~p"/ripper/identify?type=new_rip&id=#{rip.id}")}

        {:error, _changeset} ->
          {:noreply,
           socket
           |> put_flash(:error, "Could not create rip job")}
      end
    else
      {:noreply,
       socket
       |> put_flash(:error, "Title not found")}
    end
  end

  @impl true
  def handle_event("start_info", _, socket) do
    drive_index = socket.assigns.drive_index

    %Task{ref: ref} = Coordinator.info(drive_index)
    {:noreply, assign(socket, info_ref: ref)}
  end

  @impl true
  def handle_info(%MasterStatus{} = state, socket) do
    disc = get_disc(state, socket.assigns.drive_index)

    socket =
      if is_nil(disc) do
        socket
        |> put_flash(:error, "Disc no longer available")
        |> push_navigate(to: ~p"/ripper")
      else
        assign(socket, state: state, disc: disc)
      end

    {:noreply, socket}
  end

  def handle_info({:DOWN, _ref, :process, _pid, _exit_status}, socket) do
    # stray task completion messages
    {:noreply, socket}
  end

  @impl true
  def handle_info({_ref, :ok}, socket) do
    # stray task creation messages
    {:noreply, socket}
  end
end
