defmodule JackWeb.RipDetailLive do
  use JackWeb, :live_view

  alias Jack.Media
  alias Jack.Media.RipInspector

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    if connected?(socket) do
      Media.subscribe_rips(socket.assigns.current_scope)
    end

    {:ok, load_rip(socket, id)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_scope={@current_scope}
      socket={@socket}
      current_path={@current_path}
    >
      <div class="space-y-6 pb-6">
        <section class="overflow-hidden rounded-[2rem] border border-base-300/70 bg-base-100 shadow-sm">
          <div class="space-y-5 px-5 py-6 sm:px-8 sm:py-8">
            <div class="flex flex-col gap-4 lg:flex-row lg:items-start lg:justify-between">
              <div class="space-y-2">
                <div class="flex flex-wrap gap-2">
                  <.badge variant={status_badge_variant(@rip.status)} inverse>
                    {status_label(@rip.status)}
                  </.badge>
                  <.badge variant={file_badge_variant(@file_present?)}>
                    {if @file_present?, do: "File present", else: "File missing"}
                  </.badge>
                </div>
                <div>
                  <h1 class="text-3xl font-semibold tracking-tight text-base-content">
                    {@rip.disc_name}
                  </h1>
                  <p class="mt-1 text-base text-base-content/65">
                    {rip_title(@rip)}
                  </p>
                </div>
              </div>

              <div class="flex flex-wrap gap-2">
                <.link navigate={~p"/rips"} class="btn btn-ghost btn-sm">
                  <.icon name="hero-arrow-left" class="size-4" /> Back
                </.link>
                <.button
                  id="rip-detail-delete"
                  variant={:outline}
                  color={:error}
                  size={:sm}
                  phx-click="show_delete_modal"
                >
                  <.icon name="hero-trash" class="size-4" /> Delete
                </.button>
              </div>
            </div>

            <div class="grid gap-3 sm:grid-cols-2 xl:grid-cols-5">
              <.detail_item label="Ripped at" value={formatted_ripped_at(@rip)} />
              <.detail_item label="Runtime" value={format_runtime(@rip.runtime_seconds, @rip.status)} />
              <.detail_item label="Resolution" value={display_value(@rip.resolution)} />
              <.detail_item label="Started" value={format_short_datetime(@rip.started_at)} />
              <.detail_item label="Finished" value={format_short_datetime(@rip.finished_at)} />
            </div>

            <div class="flex flex-wrap gap-2">
              <.badge :if={@rip.encoding} variant={:secondary}>{@rip.encoding}</.badge>
              <.badge :if={@rip.bit_depth} variant={:info}>{format_bit_depth(@rip.bit_depth)}</.badge>
              <.badge :if={!is_nil(@rip.hdr)} variant={hdr_badge_variant(@rip.hdr)}>
                {format_hdr(@rip.hdr)}
              </.badge>
            </div>
          </div>
        </section>

        <section
          :if={@file_present? and @video_path}
          class="overflow-hidden rounded-[2rem] border border-base-300/70 bg-base-100 shadow-sm"
        >
          <div class="border-b border-base-300/80 px-5 py-4 sm:px-8">
            <h2 class="text-xl font-semibold">Playback</h2>
          </div>
          <div class="px-5 py-5 sm:px-8">
            <video
              id="rip-video-player"
              class="w-full rounded-2xl bg-black"
              controls
              preload="metadata"
            >
              <source src={~p"/rips/#{@rip.id}/video"} type="video/x-matroska" />
            </video>
          </div>
        </section>

        <section class="grid gap-4 xl:grid-cols-[1.2fr_0.8fr]">
          <div class="rounded-[2rem] border border-base-300/70 bg-base-100 px-5 py-5 shadow-sm sm:px-8">
            <h2 class="text-xl font-semibold">Output</h2>
            <div class="mt-4 space-y-4">
              <div>
                <p class="text-xs font-semibold uppercase tracking-[0.16em] text-base-content/45">
                  Directory
                </p>
                <p class="mt-1 break-all text-sm text-base-content/75">{@rip.output_path}</p>
              </div>
              <div>
                <p class="text-xs font-semibold uppercase tracking-[0.16em] text-base-content/45">
                  File
                </p>
                <p class="mt-1 break-all text-sm text-base-content/75">
                  {display_value(@video_path)}
                </p>
              </div>
            </div>
          </div>

          <div class="rounded-[2rem] border border-base-300/70 bg-base-100 px-5 py-5 shadow-sm sm:px-8">
            <h2 class="text-xl font-semibold">Status details</h2>
            <div class="mt-4 space-y-4">
              <div>
                <p class="text-xs font-semibold uppercase tracking-[0.16em] text-base-content/45">
                  Title index
                </p>
                <p class="mt-1 text-sm text-base-content/75">
                  {if @rip.title_index, do: "Title #{@rip.title_index + 1}", else: "Unknown title"}
                </p>
              </div>
              <div :if={@rip.error_message}>
                <p class="text-xs font-semibold uppercase tracking-[0.16em] text-base-content/45">
                  Failure
                </p>
                <p class="mt-1 text-sm text-error">{@rip.error_message}</p>
              </div>
            </div>
          </div>
        </section>
      </div>

      <.live_component
        module={JackWeb.Components.DeleteRipModal}
        id="delete-rip-modal"
        rip_id={@rip.id}
        title={rip_title(@rip)}
        show={@show_delete_modal}
      />
    </Layouts.app>
    """
  end

  @impl true
  def handle_event("show_delete_modal", _params, socket) do
    {:noreply, assign(socket, :show_delete_modal, true)}
  end

  @impl true
  def handle_info({:confirm_delete_rip, rip_id}, socket) do
    rip = Media.get_rip!(socket.assigns.current_scope, rip_id)

    case Media.delete_rip_with_files(socket.assigns.current_scope, rip) do
      {:ok, _rip} ->
        {:noreply,
         socket
         |> put_flash(:info, "Rip deleted")
         |> push_navigate(to: ~p"/rips")}

      {:error, {:file_delete_failed, _reason}} ->
        {:noreply,
         socket
         |> assign(:show_delete_modal, false)
         |> put_flash(:error, "Could not delete the rip file. The record was kept.")}
    end
  end

  @impl true
  def handle_info(:close_delete_rip_modal, socket) do
    {:noreply, assign(socket, :show_delete_modal, false)}
  end

  def handle_info({:updated, rip}, socket) when rip.id == socket.assigns.rip.id do
    {:noreply, load_rip(socket, rip.id)}
  end

  def handle_info({:deleted, rip}, socket) when rip.id == socket.assigns.rip.id do
    {:noreply,
     socket
     |> put_flash(:info, "Rip deleted")
     |> push_navigate(to: ~p"/rips")}
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  attr :label, :string, required: true
  attr :value, :string, required: true

  defp detail_item(assigns) do
    ~H"""
    <div class="rounded-2xl border border-base-300/70 bg-base-100 px-3 py-3">
      <p class="text-[0.7rem] font-semibold uppercase tracking-[0.16em] text-base-content/45">
        {@label}
      </p>
      <p class="mt-1 text-sm font-medium text-base-content/80">{@value}</p>
    </div>
    """
  end

  defp load_rip(socket, id) do
    rip = Media.get_rip!(socket.assigns.current_scope, id)

    video_path =
      case Media.playable_file_path(rip) do
        {:ok, path} -> path
        _ -> nil
      end

    socket
    |> assign(:rip, rip)
    |> assign(:video_path, video_path)
    |> assign(:file_present?, RipInspector.file_present?(rip.file_path, rip.output_path))
    |> assign_new(:show_delete_modal, fn -> false end)
  end

  defp rip_title(rip),
    do:
      rip.title_name ||
        if(rip.title_index, do: "Title #{rip.title_index + 1}", else: "Unknown title")

  defp status_label(:pending), do: "Pending"
  defp status_label(:ripping), do: "Ripping"
  defp status_label(:completed), do: "Completed"
  defp status_label(:failed), do: "Failed"
  defp status_label(:cancelled), do: "Cancelled"
  defp status_badge_variant(:pending), do: :warning
  defp status_badge_variant(:ripping), do: :info
  defp status_badge_variant(:completed), do: :success
  defp status_badge_variant(:failed), do: :error
  defp status_badge_variant(:cancelled), do: :ghost
  defp file_badge_variant(true), do: :success
  defp file_badge_variant(false), do: :warning
  defp hdr_badge_variant(true), do: :primary
  defp hdr_badge_variant(false), do: :ghost
  defp display_value(nil), do: "--"
  defp display_value(""), do: "--"
  defp display_value(value), do: value
  defp format_bit_depth(nil), do: "--"
  defp format_bit_depth(value), do: "#{value}-bit"
  defp format_hdr(true), do: "HDR"
  defp format_hdr(false), do: "SDR"
  defp format_hdr(nil), do: "--"
  defp format_runtime(nil, status) when status in [:pending, :ripping], do: "In progress"
  defp format_runtime(nil, _status), do: "--"
  defp format_runtime(seconds, _status), do: "#{seconds}s"

  defp formatted_ripped_at(rip),
    do: (rip.finished_at || rip.inserted_at) |> format_short_datetime()

  defp format_short_datetime(nil), do: "--"
  defp format_short_datetime(datetime), do: Calendar.strftime(datetime, "%b %-d, %Y %H:%M")
end
