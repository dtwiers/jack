defmodule JackWeb.RipDetailLive do
  use JackWeb, :live_view

  alias Jack.Media
  alias Jack.Media.RipInspector
  alias Jack.Media.Ripping
  alias JackWeb.Components.CancelRemainingModal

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
                  <p id="rip-detail-title" class="mt-1 text-base text-base-content/65">
                    {rip_title(@rip)}
                  </p>
                </div>
              </div>

              <div class="flex flex-wrap gap-2">
                <.link navigate={~p"/rips"} class="btn btn-ghost btn-sm">
                  <.icon name="hero-arrow-left" class="size-4" /> Back
                </.link>
                <.rip_actions
                  rip={@rip}
                  video_path={@video_path}
                  submission_cancel_indexes={@submission_cancel_indexes}
                />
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

            <div class="mt-4 flex flex-wrap items-center gap-3">
              <.button
                id="copy-stream-link"
                type="button"
                variant={:outline}
                color={:primary}
                size={:sm}
                phx-hook="CopyToClipboard"
              >
                <.icon name="hero-clipboard-document" class="size-4" />
                <span data-copy-label>Copy stream link</span>
              </.button>
              <p class="text-xs text-base-content/55">
                Paste into any player, e.g. <code>mpv &lt;pasted link&gt;</code>
              </p>
            </div>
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
            <h2 class="text-xl font-semibold">Durable status</h2>
            <div class="mt-4 space-y-4">
              <div id="rip-detail-progress">
                <p class="text-xs font-semibold uppercase tracking-[0.16em] text-base-content/45">
                  Task
                </p>
                <p class="mt-1 text-sm text-base-content/75">{rip_task(@rip)}</p>
                <.progress
                  :if={is_number(rip_progress(@rip))}
                  color={:info}
                  value={rip_progress(@rip)}
                  max={100}
                  class="mt-3 w-full"
                />
              </div>
              <div class="grid grid-cols-2 gap-3">
                <.status_item label="Current attempt" value={display_attempt(@rip.current_attempt)} />
                <.status_item label="Cycle" value={to_string(@rip.cycle_number || 1)} />
              </div>
              <div>
                <p class="text-xs font-semibold uppercase tracking-[0.16em] text-base-content/45">
                  Title index
                </p>
                <p id="rip-detail-title-index" class="mt-1 text-sm text-base-content/75">
                  {if @rip.title_index, do: "Title #{@rip.title_index}", else: "Unknown title"}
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

        <.attempts_section attempts={@attempts} />
      </div>

      <.live_component
        :if={terminal?(@rip.status)}
        module={JackWeb.Components.DeleteRipModal}
        id="delete-rip-modal"
        rip_id={@rip.id}
        title={rip_title(@rip)}
        show={@show_delete_modal}
      />

      <.rerip_modal :if={@show_rerip_modal} rip={@rip} />
      <CancelRemainingModal.cancel_remaining_modal
        :if={@cancel_remaining_preview}
        submission_id={@cancel_remaining_preview.submission_id}
        cancel_indexes={@cancel_remaining_preview.cancel_indexes}
        active_indexes={@cancel_remaining_preview.active_indexes}
      />
    </Layouts.app>
    """
  end

  @impl true
  def handle_event("show_delete_modal", _params, socket) do
    if terminal?(socket.assigns.rip.status) do
      {:noreply, assign(socket, :show_delete_modal, true)}
    else
      {:noreply, put_flash(socket, :error, "Only terminal rips can be deleted.")}
    end
  end

  def handle_event("check_again", _params, socket) do
    run_action(
      socket,
      &Media.check_rip_again(socket.assigns.current_scope, &1),
      "Rip check requested"
    )
  end

  def handle_event("start_rip", _params, socket) do
    run_action(socket, &Media.start_rip(socket.assigns.current_scope, &1), "Rip started")
  end

  def handle_event("copy_stream_link", _params, socket) do
    {:reply, %{url: JackWeb.RipStream.url(socket.assigns.rip.id)}, socket}
  end

  def handle_event("cancel_rip", _params, socket) do
    run_action(
      socket,
      &Media.cancel_rip(socket.assigns.current_scope, &1),
      "Rip cancellation requested"
    )
  end

  def handle_event("retry_rip", _params, socket) do
    run_action(socket, &Media.retry_rip(socket.assigns.current_scope, &1), "Rip queued for retry")
  end

  def handle_event("show_cancel_remaining", _params, socket) do
    preview = cancellation_preview(socket.assigns.current_scope, socket.assigns.rip.submission_id)

    if preview.cancel_indexes == [] do
      {:noreply, put_flash(socket, :error, "No queued titles are eligible to cancel.")}
    else
      {:noreply, assign(socket, :cancel_remaining_preview, preview)}
    end
  end

  def handle_event("close_cancel_remaining", _params, socket) do
    {:noreply, assign(socket, :cancel_remaining_preview, nil)}
  end

  def handle_event("cancel_remaining", %{"submission-id" => submission_id}, socket) do
    rip_id = socket.assigns.rip.id

    case Media.cancel_submission_remaining(socket.assigns.current_scope, submission_id) do
      {:ok, %{cancelled: cancelled}} ->
        {:noreply,
         socket
         |> assign(:cancel_remaining_preview, nil)
         |> load_rip(rip_id)
         |> put_flash(:info, cancelled_titles_message(cancelled))}

      {:error, _reason} ->
        {:noreply,
         socket
         |> assign(:cancel_remaining_preview, nil)
         |> load_rip(rip_id)
         |> put_flash(:error, "Could not cancel the remaining titles.")}
    end
  end

  def handle_event("show_rerip_modal", _params, socket) do
    if socket.assigns.rip.status == :completed do
      {:noreply, assign(socket, :show_rerip_modal, true)}
    else
      {:noreply, put_flash(socket, :error, "Only completed rips can be queued again.")}
    end
  end

  def handle_event("close_rerip_modal", _params, socket) do
    {:noreply, assign(socket, :show_rerip_modal, false)}
  end

  def handle_event("rerip", _params, socket) do
    case Media.rerip(socket.assigns.current_scope, socket.assigns.rip) do
      {:ok, rip} ->
        {:noreply,
         socket
         |> assign(:show_rerip_modal, false)
         |> put_flash(:info, "New rip queued")
         |> push_navigate(to: ~p"/rips/#{rip.id}")}

      {:error, _reason} ->
        {:noreply,
         socket
         |> assign(:show_rerip_modal, false)
         |> load_rip(socket.assigns.rip.id)
         |> put_flash(:error, "Only completed rips can be queued again.")}
    end
  end

  @impl true
  def handle_info({:confirm_delete_rip, rip_id}, socket) do
    if rip_id == socket.assigns.rip.id do
      case Media.delete_rip_with_files(socket.assigns.current_scope, socket.assigns.rip) do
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

        {:error, :active_rip} ->
          {:noreply,
           socket
           |> assign(:show_delete_modal, false)
           |> load_rip(socket.assigns.rip.id)
           |> put_flash(:error, "Only terminal rips can be deleted.")}
      end
    else
      {:noreply, socket}
    end
  end

  @impl true
  def handle_info(:close_delete_rip_modal, socket) do
    {:noreply, assign(socket, :show_delete_modal, false)}
  end

  def handle_info({:updated, rip}, socket) when rip.id == socket.assigns.rip.id do
    {:noreply, load_rip(socket, rip.id)}
  end

  def handle_info({:created, _rip}, socket), do: {:noreply, socket}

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

  attr :rip, :any, required: true
  attr :video_path, :string, default: nil
  attr :submission_cancel_indexes, :list, required: true

  defp rip_actions(assigns) do
    ~H"""
    <.button
      :if={@rip.status == :pending}
      id="rip-detail-start"
      variant={:outline}
      color={:success}
      size={:sm}
      phx-click="start_rip"
      phx-disable-with="Starting..."
    >
      <.icon name="hero-play" class="size-4" /> Start rip
    </.button>
    <.link
      id="rip-detail-identify"
      navigate={~p"/ripper/identify?type=new_rip&id=#{@rip.id}"}
      class="btn btn-outline btn-sm"
    >
      <.icon name="hero-tag" class="size-4" /> Identify
    </.link>
    <.link
      :if={@video_path}
      id="rip-detail-playback"
      href={~p"/rips/#{@rip.id}/video"}
      class="btn btn-outline btn-sm"
    >
      <.icon name="hero-play" class="size-4" /> Playback
    </.link>
    <.button
      :if={@rip.status == :waiting_for_disc}
      id="rip-detail-check-again"
      variant={:outline}
      color={:primary}
      size={:sm}
      phx-click="check_again"
    >
      <.icon name="hero-arrow-path" class="size-4" /> Check again
    </.button>
    <.button
      :if={cancellable?(@rip.status)}
      id="rip-detail-cancel"
      variant={:outline}
      color={:error}
      size={:sm}
      phx-click="cancel_rip"
    >
      <.icon name="hero-x-mark" class="size-4" /> Cancel
    </.button>
    <.button
      :if={
        @rip.submission_id &&
          Enum.any?(@submission_cancel_indexes, &(&1 != @rip.title_index))
      }
      id="rip-detail-cancel-remaining"
      variant={:outline}
      color={:warning}
      size={:sm}
      phx-click="show_cancel_remaining"
      phx-value-submission-id={@rip.submission_id}
    >
      <.icon name="hero-x-mark" class="size-4" /> Cancel remaining
    </.button>

    <.button
      :if={retryable?(@rip.status)}
      id="rip-detail-retry"
      variant={:outline}
      color={:primary}
      size={:sm}
      phx-click="retry_rip"
    >
      <.icon name="hero-arrow-path" class="size-4" /> Retry
    </.button>
    <.button
      :if={@rip.status == :completed}
      id="rip-detail-rerip"
      variant={:outline}
      color={:warning}
      size={:sm}
      phx-click="show_rerip_modal"
    >
      <.icon name="hero-arrow-uturn-right" class="size-4" /> Rerip
    </.button>
    <.button
      :if={terminal?(@rip.status)}
      id="rip-detail-delete"
      variant={:outline}
      color={:error}
      size={:sm}
      phx-click="show_delete_modal"
    >
      <.icon name="hero-trash" class="size-4" /> Delete
    </.button>
    """
  end

  attr :label, :string, required: true
  attr :value, :string, required: true

  defp status_item(assigns) do
    ~H"""
    <div>
      <p class="text-xs font-semibold uppercase tracking-[0.16em] text-base-content/45">{@label}</p>
      <p class="mt-1 text-sm text-base-content/75">{@value}</p>
    </div>
    """
  end

  attr :attempts, :list, required: true

  defp attempts_section(assigns) do
    ~H"""
    <section id="rip-attempts" class="rounded-[2rem] border border-base-300/70 bg-base-100 shadow-sm">
      <div class="border-b border-base-300/80 px-5 py-4 sm:px-8">
        <h2 class="text-xl font-semibold">Attempts</h2>
      </div>
      <div class="divide-y divide-base-300/70">
        <p
          :if={@attempts == []}
          id="rip-attempts-empty"
          class="px-5 py-8 text-center text-sm text-base-content/55 sm:px-8"
        >
          No rip attempts have started yet.
        </p>
        <article
          :for={attempt <- @attempts}
          id={"rip-attempt-#{attempt.attempt_number}"}
          class="grid gap-3 px-5 py-4 sm:grid-cols-[auto_1fr_auto] sm:items-center sm:px-8"
        >
          <span class="text-sm font-semibold">Attempt {attempt.attempt_number}</span>
          <span class="min-w-0 text-sm text-base-content/60">
            Cycle {attempt.cycle_number} - {attempt_status_label(attempt.status)}
            <span :if={attempt.validation_result}>{" - #{attempt.validation_result}"}</span>
            <span :if={attempt.error_message} class="block truncate text-error">
              {attempt.error_message}
            </span>
          </span>
          <span class="text-xs text-base-content/50">
            {format_runtime(attempt.runtime_seconds, attempt.status)}
          </span>
        </article>
      </div>
    </section>
    """
  end

  attr :rip, :any, required: true

  defp rerip_modal(assigns) do
    ~H"""
    <dialog id="rerip-modal" open class="modal">
      <div class="modal-box max-w-md rounded-[1.5rem] border border-base-300 bg-base-100 shadow-xl">
        <div class="space-y-4">
          <div class="space-y-2">
            <.badge variant={:warning} size={:xs}>Create a new rip</.badge>
            <h2 class="text-xl font-semibold">Rip this title again?</h2>
            <p class="text-sm leading-6 text-base-content/70">
              This keeps the completed rip and queues a separate replacement rip.
            </p>
          </div>
          <p class="rounded-2xl border border-base-300/70 bg-base-200/40 px-4 py-3 text-sm font-medium">
            {rip_title(@rip)}
          </p>
          <div class="flex flex-col-reverse gap-2 sm:flex-row sm:justify-end">
            <.button id="cancel-rerip" type="button" variant={:ghost} phx-click="close_rerip_modal">
              Cancel
            </.button>
            <.button
              id="confirm-rerip"
              type="button"
              variant={:outline}
              color={:warning}
              phx-click="rerip"
            >
              <.icon name="hero-arrow-uturn-right" class="size-4" /> Queue rerip
            </.button>
          </div>
        </div>
      </div>
    </dialog>
    """
  end

  defp load_rip(socket, id) do
    case Media.get_rip(socket.assigns.current_scope, id) do
      nil ->
        socket
        |> put_flash(:error, "The requested rip could not be found.")
        |> push_navigate(to: ~p"/rips")

      rip ->
        video_path =
          case Media.playable_file_path(rip) do
            {:ok, path} -> path
            _ -> nil
          end

        socket
        |> assign(:rip, rip)
        |> assign(:attempts, Ripping.list_attempts(rip.id))
        |> assign(:video_path, video_path)
        |> assign(:file_present?, RipInspector.file_present?(rip.file_path, rip.output_path))
        |> assign(
          :submission_cancel_indexes,
          submission_cancellable_indexes(socket.assigns.current_scope, rip.submission_id)
        )
        |> assign_new(:show_delete_modal, fn -> false end)
        |> assign_new(:show_rerip_modal, fn -> false end)
        |> assign_new(:cancel_remaining_preview, fn -> nil end)
    end
  end

  defp submission_cancellable_indexes(_scope, nil), do: []

  defp submission_cancellable_indexes(scope, submission_id) do
    scope
    |> Media.list_submission_rips(submission_id)
    |> Enum.filter(&Ripping.queued_cancellable?(&1.status))
    |> Enum.map(& &1.title_index)
    |> Enum.sort()
  end

  defp cancellation_preview(scope, submission_id) do
    rips = Media.list_submission_rips(scope, submission_id)

    %{
      submission_id: submission_id,
      cancel_indexes:
        rips
        |> Enum.filter(&Ripping.queued_cancellable?(&1.status))
        |> Enum.map(& &1.title_index),
      active_indexes:
        rips
        |> Enum.filter(&(&1.status in [:validating_disc, :ripping, :cancelling]))
        |> Enum.map(& &1.title_index)
    }
  end

  defp cancelled_titles_message([]), do: "Cancelled 0 queued titles."

  defp cancelled_titles_message(rips) do
    indexes = Enum.map_join(rips, ", ", & &1.title_index)
    "Cancelled #{length(rips)} queued titles: #{indexes}"
  end

  defp rip_title(rip),
    do:
      rip.title_name || if(rip.title_index, do: "Title #{rip.title_index}", else: "Unknown title")

  defp status_label(:pending), do: "Pending"
  defp status_label(:validating_disc), do: "Validating disc"
  defp status_label(:waiting_for_disc), do: "Waiting for disc"
  defp status_label(:ripping), do: "Ripping"
  defp status_label(:retrying), do: "Retrying"
  defp status_label(:cancelling), do: "Cancelling"
  defp status_label(:completed), do: "Completed"
  defp status_label(:failed), do: "Failed"
  defp status_label(:cancelled), do: "Cancelled"
  defp status_label(_), do: "Unknown"
  defp status_badge_variant(:pending), do: :warning
  defp status_badge_variant(:validating_disc), do: :warning
  defp status_badge_variant(:waiting_for_disc), do: :warning
  defp status_badge_variant(:ripping), do: :info
  defp status_badge_variant(:retrying), do: :info
  defp status_badge_variant(:cancelling), do: :error
  defp status_badge_variant(:completed), do: :success
  defp status_badge_variant(:failed), do: :error
  defp status_badge_variant(:cancelled), do: :ghost
  defp status_badge_variant(_), do: :ghost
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

  defp format_runtime(nil, status)
       when status in [
              :pending,
              :validating_disc,
              :waiting_for_disc,
              :ripping,
              :retrying,
              :cancelling
            ],
       do: "In progress"

  defp format_runtime(nil, _status), do: "--"
  defp format_runtime(seconds, _status), do: "#{seconds}s"

  defp formatted_ripped_at(rip),
    do: (rip.finished_at || rip.inserted_at) |> format_short_datetime()

  defp format_short_datetime(nil), do: "--"
  defp format_short_datetime(datetime), do: Calendar.strftime(datetime, "%b %-d, %Y %H:%M")

  defp terminal?(status), do: status in [:completed, :failed, :cancelled]

  defp cancellable?(status),
    do: status in [:pending, :validating_disc, :waiting_for_disc, :ripping, :retrying]

  defp retryable?(status), do: status in [:failed, :cancelled]

  defp rip_progress(rip), do: rip.overall_progress_percent || rip.current_progress_percent

  defp rip_task(rip), do: rip.current_task || rip.overall_task || status_label(rip.status)

  defp display_attempt(nil), do: "Not started"
  defp display_attempt(attempt), do: "Attempt #{attempt}"

  defp attempt_status_label(status),
    do: status |> to_string() |> String.replace("_", " ") |> String.capitalize()

  defp run_action(socket, action, success_message) do
    case action.(socket.assigns.rip) do
      {:ok, rip} ->
        {:noreply, socket |> load_rip(rip.id) |> put_flash(:info, success_message)}

      {:error, _reason} ->
        {:noreply,
         socket
         |> load_rip(socket.assigns.rip.id)
         |> put_flash(:error, "This action is no longer available.")}
    end
  end
end
