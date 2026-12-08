defmodule JackWeb.RipJobsLive do
  use JackWeb, :live_view

  alias Jack.Media
  alias Jack.Media.RipInspector
  alias Jack.Media.Ripping
  alias JackWeb.Components.CancelRemainingModal

  @filter_options [:all, :in_progress, :completed, :failed, :cancelled]

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      Media.subscribe_rips(socket.assigns.current_scope)
    end

    {:ok,
     socket
     |> stream_configure(:rip_jobs, dom_id: fn rip -> "rip-job-card-#{rip.id}" end)
     |> load_jobs(:all)}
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
        <section class="overflow-hidden rounded-xl border border-base-300/70 bg-[radial-gradient(circle_at_top_left,_rgba(255,255,255,0.22),_transparent_34%),linear-gradient(135deg,_color-mix(in_oklab,_var(--color-primary)_15%,_var(--color-base-100))_0%,_var(--color-base-100)_45%,_color-mix(in_oklab,_var(--color-secondary)_14%,_var(--color-base-100))_100%)] shadow-xl shadow-base-content/5">
          <div class="space-y-6 px-5 py-6 sm:px-8 sm:py-8">
            <div class="flex flex-col gap-5 lg:flex-row lg:items-end lg:justify-between">
              <div class="max-w-2xl space-y-2">
                <div class="inline-flex w-fit items-center gap-2 rounded-full border border-primary/20 bg-primary/10 px-3 py-1 text-xs font-semibold uppercase tracking-[0.22em] text-primary">
                  <span class="size-2 rounded-full bg-primary animate-pulse"></span> Rip activity
                </div>
                <div class="space-y-2">
                  <h1 class="font-serif text-3xl tracking-tight text-base-content sm:text-4xl">
                    Rip Jobs
                  </h1>
                  <p class="max-w-xl text-sm leading-6 text-base-content/70 sm:text-base">
                    Monitor, manage, & clean rip jobs.
                  </p>
                </div>
              </div>

              <div class="grid grid-cols-2 gap-3 sm:grid-cols-4">
                <.stat_card label="All jobs" value={length(@jobs)} accent="text-primary" />
                <.stat_card
                  label="In progress"
                  value={status_count(@jobs, active_statuses())}
                  accent="text-info"
                />
                <.stat_card
                  label="Completed"
                  value={status_count(@jobs, [:completed])}
                  accent="text-success"
                />
                <.stat_card
                  label="Failed"
                  value={status_count(@jobs, [:failed, :cancelled])}
                  accent="text-error"
                />
              </div>
            </div>

            <div class="flex flex-col gap-3 lg:flex-row lg:items-center lg:justify-between">
              <div class="flex snap-x gap-2 overflow-x-auto pb-1" id="rip-jobs-filters">
                <%= for filter <- @filter_options do %>
                  <% count = filter_count(@jobs, filter) %>
                  <button
                    id={"rip-jobs-filter-#{filter}"}
                    type="button"
                    phx-click="set_filter"
                    phx-value-filter={filter}
                    class={[
                      "inline-flex shrink-0 items-center gap-2 rounded-sm border px-4 py-2 text-sm font-medium transition duration-200",
                      if @selected_filter == filter do
                        "border-primary/40 bg-primary text-primary-content shadow-md shadow-primary/20"
                      else
                        "border-base-300 bg-base-100/80 text-base-content/70 hover:border-primary/25 hover:text-base-content"
                      end
                    ]}
                  >
                    <span>{filter_label(filter)}</span>
                    <.badge variant={:neutral} size={:xs}>
                      {count}
                    </.badge>
                  </button>
                <% end %>
              </div>

              <p class="text-sm text-base-content/60">
                Showing {@visible_count} of {length(@jobs)} jobs
              </p>
            </div>
          </div>
        </section>

        <section
          :if={@visible_count == 0}
          id="rip-jobs-empty"
          class="rounded-xl border border-dashed border-base-300 bg-base-100/80 px-6 py-14 text-center shadow-sm"
        >
          <div class="mx-auto flex max-w-md flex-col items-center gap-4">
            <div class="flex size-16 items-center justify-center rounded-full bg-base-200 text-base-content/60">
              <.icon name="hero-film" class="size-8" />
            </div>
            <div class="space-y-2">
              <h2 class="text-xl font-semibold">No jobs in this view yet</h2>
              <p class="text-sm leading-6 text-base-content/65">
                Start a new rip from the drives screen and it will appear here automatically.
              </p>
            </div>
            <.link navigate={~p"/ripper"} class="btn btn-primary btn-sm">
              <.icon name="hero-circle-stack" class="size-4" /> Open drives
            </.link>
          </div>
        </section>

        <section :if={@visible_count > 0} class="space-y-4">
          <div id="rip-jobs-cards" phx-update="stream" class="grid gap-4">
            <%= for {id, job} <- @streams.rip_jobs do %>
              <article
                id={id}
                class="overflow-hidden rounded-[1.75rem] border border-base-300 bg-base-100 shadow-sm transition duration-200 hover:-translate-y-0.5 hover:shadow-lg hover:shadow-base-content/5"
              >
                <div class="border-b border-base-300/80 bg-[linear-gradient(135deg,_color-mix(in_oklab,_var(--color-primary)_9%,_transparent)_0%,_transparent_70%)] px-5 py-4">
                  <div class="flex flex-col gap-3 lg:flex-row lg:items-start lg:justify-between">
                    <div class="min-w-0 space-y-1">
                      <h2 class="truncate text-lg font-semibold text-base-content">
                        {job.disc_name}
                      </h2>
                      <p id={"rip-job-title-#{job.id}"} class="text-sm text-base-content/60">
                        {rip_title(job)} • Drive {job.drive_index}
                      </p>
                    </div>
                    <div class="flex flex-wrap gap-2">
                      <.badge variant={status_badge_variant(job.status)} inverse>
                        {status_label(job.status)}
                      </.badge>
                      <span :if={job.queue_label} id={"rip-job-queue-position-#{job.queue_job_id}"}>
                        <.badge variant={:info}>{job.queue_label}</.badge>
                      </span>
                      <.badge variant={file_badge_variant(job.file_present?)}>
                        {if job.file_present?, do: "File present", else: "File missing"}
                      </.badge>
                      <.badge :if={job.encoding} variant={:secondary}>
                        {job.encoding}
                      </.badge>
                      <.badge :if={job.bit_depth} variant={:info}>
                        {format_bit_depth(job.bit_depth)}
                      </.badge>
                      <.badge :if={!is_nil(job.hdr)} variant={hdr_badge_variant(job.hdr)}>
                        {format_hdr(job.hdr)}
                      </.badge>
                    </div>
                  </div>

                  <div class="mt-4 flex flex-wrap gap-2">
                    <.link navigate={~p"/rips/#{job.id}"} class="btn btn-primary btn-sm">
                      <.icon name="hero-eye" class="size-4" /> View
                    </.link>
                    <.button
                      :if={job.status == :pending}
                      id={"rip-job-start-#{job.id}"}
                      variant={:outline}
                      color={:success}
                      size={:sm}
                      phx-click="start_rip"
                      phx-value-rip-id={job.id}
                      phx-disable-with="Starting..."
                    >
                      <.icon name="hero-play" class="size-4" /> Start rip
                    </.button>
                    <.button
                      :if={job.status == :waiting_for_disc}
                      id={"rip-job-check-again-#{job.id}"}
                      variant={:outline}
                      color={:primary}
                      size={:sm}
                      phx-click="check_again"
                      phx-value-rip-id={job.id}
                    >
                      <.icon name="hero-arrow-path" class="size-4" /> Check again
                    </.button>
                    <.button
                      :if={cancellable?(job.status)}
                      id={"rip-job-cancel-#{job.id}"}
                      variant={:outline}
                      color={:error}
                      size={:sm}
                      phx-click="cancel_rip"
                      phx-value-rip-id={job.id}
                    >
                      <.icon name="hero-x-mark" class="size-4" /> Cancel
                    </.button>
                    <.button
                      :if={
                        job.submission_cancel_indexes != [] and
                          Enum.any?(job.submission_cancel_indexes, &(&1 != job.title_index))
                      }
                      id={"rip-job-cancel-remaining-#{job.id}"}
                      variant={:outline}
                      color={:warning}
                      size={:sm}
                      phx-click="show_cancel_remaining"
                      phx-value-submission-id={job.submission_id}
                    >
                      <.icon name="hero-x-mark" class="size-4" /> Cancel remaining
                    </.button>

                    <.button
                      :if={retryable?(job.status)}
                      id={"rip-job-retry-#{job.id}"}
                      variant={:outline}
                      color={:primary}
                      size={:sm}
                      phx-click="retry_rip"
                      phx-value-rip-id={job.id}
                    >
                      <.icon name="hero-arrow-path" class="size-4" /> Retry
                    </.button>
                    <.button
                      :if={terminal?(job.status)}
                      id={"rip-job-delete-#{job.id}"}
                      variant={:outline}
                      color={:error}
                      size={:sm}
                      phx-click="show_delete_modal"
                      phx-value-rip-id={job.id}
                    >
                      <.icon name="hero-trash" class="size-4" /> Delete
                    </.button>
                  </div>
                </div>

                <div class="space-y-4 px-5 py-5">
                  <div class="grid grid-cols-2 gap-3 xl:grid-cols-5">
                    <.detail_item label="Ripped at" value={formatted_ripped_at(job)} />
                    <.detail_item
                      label="Runtime"
                      value={format_runtime(job.runtime_seconds, job.status)}
                    />
                    <.detail_item label="Resolution" value={display_value(job.resolution)} />
                    <.detail_item label="Started" value={format_short_datetime(job.started_at)} />
                    <.detail_item label="Finished" value={format_short_datetime(job.finished_at)} />
                  </div>

                  <div
                    :if={active?(job.status)}
                    id={"rip-job-progress-#{job.id}"}
                    class="space-y-2 rounded-2xl border border-info/20 bg-info/5 px-4 py-3"
                  >
                    <div class="flex flex-wrap items-center justify-between gap-2 text-sm">
                      <span class="font-medium text-base-content/80">{rip_task(job)}</span>
                      <span :if={job.current_attempt} class="text-base-content/60">
                        Attempt {job.current_attempt}
                      </span>
                    </div>
                    <.progress
                      :if={is_number(rip_progress(job))}
                      color={:info}
                      value={rip_progress(job)}
                      max={100}
                      class="w-full"
                    />
                  </div>

                  <div class="space-y-2 rounded-2xl border border-base-300/70 bg-base-200/40 px-4 py-3">
                    <p class="text-xs font-semibold uppercase tracking-[0.2em] text-base-content/45">
                      Output
                    </p>
                    <p class="break-all text-sm text-base-content/70">{job.output_path}</p>
                    <p :if={job.error_message} class="text-sm text-error">
                      {job.error_message}
                    </p>
                  </div>
                </div>
              </article>
            <% end %>
          </div>
        </section>
      </div>

      <.live_component
        :if={@delete_modal_rip}
        module={JackWeb.Components.DeleteRipModal}
        id="delete-rip-modal"
        rip_id={@delete_modal_rip.id}
        title={rip_title(@delete_modal_rip)}
        show={true}
      />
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
  def handle_event("set_filter", %{"filter" => filter}, socket) do
    selected_filter = parse_filter(filter)
    {:noreply, assign_jobs(socket, socket.assigns.jobs, selected_filter)}
  end

  def handle_event("check_again", %{"rip-id" => rip_id}, socket) do
    run_rip_action(
      socket,
      rip_id,
      &Media.check_rip_again(socket.assigns.current_scope, &1),
      "Rip check requested"
    )
  end

  def handle_event("start_rip", %{"rip-id" => rip_id}, socket) do
    run_rip_action(
      socket,
      rip_id,
      &Media.start_rip(socket.assigns.current_scope, &1),
      "Rip started"
    )
  end

  def handle_event("cancel_rip", %{"rip-id" => rip_id}, socket) do
    run_rip_action(
      socket,
      rip_id,
      &Media.cancel_rip(socket.assigns.current_scope, &1),
      "Rip cancellation requested"
    )
  end

  def handle_event("retry_rip", %{"rip-id" => rip_id}, socket) do
    run_rip_action(
      socket,
      rip_id,
      &Media.retry_rip(socket.assigns.current_scope, &1),
      "Rip queued for retry"
    )
  end

  def handle_event("show_delete_modal", %{"rip-id" => rip_id}, socket) do
    case current_rip(socket, rip_id) do
      %{status: status} = rip when status in [:completed, :failed, :cancelled] ->
        {:noreply, assign(socket, :delete_modal_rip, rip)}

      _ ->
        {:noreply, put_flash(socket, :error, "Only terminal rips can be deleted.")}
    end
  end

  def handle_event("show_cancel_remaining", %{"submission-id" => submission_id}, socket) do
    preview = cancellation_preview(socket.assigns.current_scope, submission_id)

    if preview.cancel_indexes == [] do
      {:noreply,
       socket
       |> assign(:cancel_remaining_preview, nil)
       |> put_flash(:error, "No queued titles are eligible to cancel.")}
    else
      {:noreply, assign(socket, :cancel_remaining_preview, preview)}
    end
  end

  def handle_event("close_cancel_remaining", _params, socket) do
    {:noreply, assign(socket, :cancel_remaining_preview, nil)}
  end

  def handle_event("cancel_remaining", %{"submission-id" => submission_id}, socket) do
    case Media.cancel_submission_remaining(socket.assigns.current_scope, submission_id) do
      {:ok, %{cancelled: cancelled}} ->
        {:noreply,
         socket
         |> assign(:cancel_remaining_preview, nil)
         |> refresh_jobs()
         |> put_flash(:info, cancelled_titles_message(cancelled))}

      {:error, _reason} ->
        {:noreply,
         socket
         |> assign(:cancel_remaining_preview, nil)
         |> refresh_jobs()
         |> put_flash(:error, "Could not cancel the remaining titles.")}
    end
  end

  @impl true
  def handle_info({:created, _rip}, socket), do: {:noreply, refresh_jobs(socket)}

  def handle_info({:updated, _rip}, socket), do: {:noreply, refresh_jobs(socket)}

  def handle_info({:deleted, _rip}, socket), do: {:noreply, refresh_jobs(socket)}

  def handle_info({:confirm_delete_rip, rip_id}, socket) do
    case current_rip(socket, rip_id) do
      nil ->
        {:noreply,
         socket
         |> assign(:delete_modal_rip, nil)
         |> put_flash(:error, "This rip no longer exists.")}

      rip ->
        case Media.delete_rip_with_files(socket.assigns.current_scope, rip) do
          {:ok, _rip} ->
            {:noreply,
             socket
             |> assign(:delete_modal_rip, nil)
             |> refresh_jobs()
             |> put_flash(:info, "Rip deleted")}

          {:error, {:file_delete_failed, _reason}} ->
            {:noreply,
             socket
             |> assign(:delete_modal_rip, nil)
             |> put_flash(:error, "Could not delete the rip file. The record was kept.")}

          {:error, :active_rip} ->
            {:noreply,
             socket
             |> assign(:delete_modal_rip, nil)
             |> refresh_jobs()
             |> put_flash(:error, "Only terminal rips can be deleted.")}
        end
    end
  end

  def handle_info(:close_delete_rip_modal, socket) do
    {:noreply, assign(socket, :delete_modal_rip, nil)}
  end

  attr :label, :string, required: true
  attr :value, :any, required: true
  attr :accent, :string, required: true

  defp stat_card(assigns) do
    ~H"""
    <div class="rounded-lg border border-base-300/70 bg-base-100/80 px-4 py-3 shadow-sm backdrop-blur">
      <p class="text-[0.7rem] font-semibold uppercase tracking-[0.18em] text-base-content/50">
        {@label}
      </p>
      <p class={["mt-2 text-2xl font-semibold tracking-tight", @accent]}>{@value}</p>
    </div>
    """
  end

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

  defp load_jobs(socket, selected_filter) do
    assign_jobs(socket, fetch_jobs(socket.assigns.current_scope), selected_filter)
  end

  defp refresh_jobs(socket) do
    assign_jobs(socket, fetch_jobs(socket.assigns.current_scope), socket.assigns.selected_filter)
  end

  defp assign_jobs(socket, jobs, selected_filter) do
    visible_jobs = filter_jobs(jobs, selected_filter)

    socket
    |> assign(:filter_options, @filter_options)
    |> assign(:selected_filter, selected_filter)
    |> assign(:jobs, jobs)
    |> assign(:visible_count, length(visible_jobs))
    |> assign_new(:delete_modal_rip, fn -> nil end)
    |> assign_new(:cancel_remaining_preview, fn -> nil end)
    |> stream(:rip_jobs, visible_jobs, reset: true)
  end

  defp fetch_jobs(scope) do
    queue_rows = Media.list_rips_for_queue(scope)

    cancellable_indexes =
      Enum.reduce(queue_rows, %{}, fn %{rip: rip}, indexes_by_submission ->
        if rip.submission_id && Ripping.queued_cancellable?(rip.status) do
          Map.update(
            indexes_by_submission,
            rip.submission_id,
            [rip.title_index],
            &[rip.title_index | &1]
          )
        else
          indexes_by_submission
        end
      end)

    Enum.map(queue_rows, fn %{rip: rip, job: queue_job, queue_label: queue_label} ->
      rip
      |> Map.put(:file_present?, RipInspector.file_present?(rip.file_path, rip.output_path))
      |> Map.put(:queue_label, queue_label)
      |> Map.put(:queue_job_id, queue_job && queue_job.id)
      |> Map.put(:submission_cancel_indexes, Map.get(cancellable_indexes, rip.submission_id, []))
    end)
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

  defp filter_jobs(jobs, :all), do: jobs

  defp filter_jobs(jobs, :in_progress),
    do: Enum.filter(jobs, &active?(&1.status))

  defp filter_jobs(jobs, filter), do: Enum.filter(jobs, &(&1.status == filter))

  defp parse_filter(filter) when is_binary(filter) do
    filter
    |> String.to_existing_atom()
    |> then(fn parsed -> if parsed in @filter_options, do: parsed, else: :all end)
  rescue
    ArgumentError -> :all
  end

  defp filter_label(:all), do: "All"
  defp filter_label(:in_progress), do: "In Progress"
  defp filter_label(:completed), do: "Completed"
  defp filter_label(:failed), do: "Failed"
  defp filter_label(:cancelled), do: "Cancelled"

  defp filter_count(jobs, filter), do: jobs |> filter_jobs(filter) |> length()
  defp status_count(jobs, statuses), do: Enum.count(jobs, &(&1.status in statuses))

  defp active_statuses,
    do: [:pending, :validating_disc, :waiting_for_disc, :ripping, :retrying, :cancelling]

  defp active?(status), do: status in active_statuses()
  defp terminal?(status), do: status in [:completed, :failed, :cancelled]

  defp cancellable?(status),
    do: status in [:pending, :validating_disc, :waiting_for_disc, :ripping, :retrying]

  defp retryable?(status), do: status in [:failed, :cancelled]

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

  defp format_bit_depth(value), do: "#{value}-bit"

  defp format_hdr(true), do: "HDR"
  defp format_hdr(false), do: "SDR"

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

  defp format_runtime(seconds, _status) do
    hours = div(seconds, 3600)
    minutes = div(rem(seconds, 3600), 60)
    remaining_seconds = rem(seconds, 60)

    cond do
      hours > 0 -> "#{hours}h #{minutes}m #{remaining_seconds}s"
      minutes > 0 -> "#{minutes}m #{remaining_seconds}s"
      true -> "#{remaining_seconds}s"
    end
  end

  defp formatted_ripped_at(job) do
    job.finished_at ||
      job.inserted_at
      |> format_short_datetime()
  end

  defp format_short_datetime(nil), do: "--"

  defp format_short_datetime(datetime) do
    Calendar.strftime(datetime, "%b %-d, %Y %H:%M")
  end

  defp rip_title(rip) do
    title_name = rip.title_name || "Unknown title"

    title_index =
      if is_integer(rip.title_index), do: "Title #{rip.title_index}", else: "Unknown title index"

    "#{title_name} • #{title_index}"
  end

  defp rip_progress(rip), do: rip.overall_progress_percent || rip.current_progress_percent

  defp rip_task(rip) do
    rip.current_task || rip.overall_task || status_label(rip.status)
  end

  defp run_rip_action(socket, rip_id, action, success_message) do
    case current_rip(socket, rip_id) do
      nil ->
        {:noreply, put_flash(socket, :error, "This rip no longer exists.")}

      rip ->
        case action.(rip) do
          {:ok, _updated_rip} ->
            {:noreply, socket |> refresh_jobs() |> put_flash(:info, success_message)}

          {:error, _reason} ->
            {:noreply,
             socket |> refresh_jobs() |> put_flash(:error, "This action is no longer available.")}
        end
    end
  end

  defp current_rip(socket, rip_id) do
    with {id, ""} <- Integer.parse(to_string(rip_id)) do
      Enum.find(socket.assigns.jobs, &(&1.id == id))
    end
  end
end
