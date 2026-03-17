defmodule JackWeb.RipJobsLive do
  use JackWeb, :live_view

  alias Jack.Makemkvcon.RipManager
  alias Jack.Media
  alias Jack.Media.RipInspector

  @filter_options [:all, :in_progress, :completed, :failed, :cancelled]

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      RipManager.subscribe()
      Media.subscribe_rips(socket.assigns.current_scope)
    end

    {:ok, load_jobs(socket, :all)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.ripper_app flash={@flash} current_scope={@current_scope}>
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
                  value={status_count(@jobs, [:pending, :ripping])}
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
                  <.button
                    id={"rip-jobs-filter-#{filter}"}
                    type="button"
                    phx-click="set_filter"
                    phx-value-filter={filter}
                    class={
                      "inline-flex shrink-0 items-center gap-2 rounded-sm border px-4 py-2 text-sm font-medium transition duration-200" <>
                      if(@selected_filter == filter,
                        do:
                          " border-primary/40 bg-primary text-primary-content shadow-md shadow-primary/20",
                        else:
                          " border-base-300 bg-base-100/80 text-base-content/70 hover:border-primary/25 hover:text-base-content"
                      )
                    }
                  >
                    <span>{filter_label(filter)}</span>
                    <span class={[
                      "rounded-full px-2 py-0.5 text-xs",
                      if(@selected_filter == filter,
                        do: "bg-primary-content/15 text-primary-content",
                        else: "bg-base-200 text-base-content/60"
                      )
                    ]}>
                      {filter_count(@jobs, filter)}
                    </span>
                  </.button>
                <% end %>
              </div>

              <p class="text-sm text-base-content/60">
                Showing {length(@visible_jobs)} of {length(@jobs)} jobs
              </p>
            </div>
          </div>
        </section>

        <section
          :if={@visible_jobs == []}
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

        <section :if={@visible_jobs != []} class="space-y-4">
          <div id="rip-jobs-cards" class="grid gap-4">
            <%= for job <- @visible_jobs do %>
              <article
                id={"rip-job-card-#{job.id}"}
                class="overflow-hidden rounded-[1.75rem] border border-base-300 bg-base-100 shadow-sm transition duration-200 hover:-translate-y-0.5 hover:shadow-lg hover:shadow-base-content/5"
              >
                <div class="border-b border-base-300/80 bg-[linear-gradient(135deg,_color-mix(in_oklab,_var(--color-primary)_9%,_transparent)_0%,_transparent_70%)] px-5 py-4">
                  <div class="flex flex-col gap-3 lg:flex-row lg:items-start lg:justify-between">
                    <div class="min-w-0 space-y-1">
                      <h2 class="truncate text-lg font-semibold text-base-content">
                        {job.disc_name}
                      </h2>
                      <p class="text-sm text-base-content/60">
                        {rip_title(job)} • Drive {job.drive_index}
                      </p>
                    </div>
                    <div class="flex flex-wrap gap-2">
                      <.badge variant={status_badge_variant(job.status)} inverse>
                        {status_label(job.status)}
                      </.badge>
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
                    <button
                      id={"rip-job-delete-#{job.id}"}
                      type="button"
                      class="btn btn-error btn-outline btn-sm"
                      phx-click="show_delete_modal"
                      phx-value-rip-id={job.id}
                    >
                      <.icon name="hero-trash" class="size-4" /> Delete
                    </button>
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
    </Layouts.ripper_app>
    """
  end

  @impl true
  def handle_event("set_filter", %{"filter" => filter}, socket) do
    selected_filter = parse_filter(filter)
    {:noreply, assign_jobs(socket, socket.assigns.jobs, selected_filter)}
  end

  def handle_event("show_delete_modal", %{"rip-id" => rip_id}, socket) do
    rip = Media.get_rip!(socket.assigns.current_scope, rip_id)
    {:noreply, assign(socket, :delete_modal_rip, rip)}
  end

  @impl true
  def handle_info({:created, _rip}, socket), do: {:noreply, refresh_jobs(socket)}

  def handle_info({:updated, _rip}, socket), do: {:noreply, refresh_jobs(socket)}

  def handle_info({:deleted, _rip}, socket), do: {:noreply, refresh_jobs(socket)}

  def handle_info({:rip_job_updated, job}, socket) do
    send_update(JackWeb.Components.StatusBar, id: "status-bar", job_updated: job)
    {:noreply, refresh_jobs(socket)}
  end

  def handle_info({:rip_job_deleted, job_id}, socket) do
    send_update(JackWeb.Components.StatusBar, id: "status-bar", job_deleted: job_id)
    {:noreply, refresh_jobs(socket)}
  end

  def handle_info({:confirm_delete_rip, rip_id}, socket) do
    rip = Media.get_rip!(socket.assigns.current_scope, rip_id)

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
    socket
    |> assign(:filter_options, @filter_options)
    |> assign(:selected_filter, selected_filter)
    |> assign(:jobs, jobs)
    |> assign(:visible_jobs, filter_jobs(jobs, selected_filter))
    |> assign_new(:delete_modal_rip, fn -> nil end)
    |> push_status_bar()
  end

  defp push_status_bar(socket) do
    jobs = socket.assigns[:jobs] || []

    active_jobs =
      jobs
      |> Enum.filter(&(&1.status == :ripping))
      |> Enum.sort_by(&Map.get(&1, :title_progress, 0), :desc)
      |> Enum.take(1)

    send_update(JackWeb.Components.StatusBar, id: "status-bar", jobs: active_jobs)
    socket
  end

  defp fetch_jobs(scope) do
    rips = scope |> Media.list_rips()
    active_jobs = RipManager.get_jobs()

    job_by_rip_id =
      Enum.flat_map(active_jobs, fn job ->
        Enum.map(job.titles, fn title_idx ->
          {job.rip_map[title_idx], job}
        end)
      end)
      |> Map.new()

    Enum.map(rips, fn rip ->
      rip =
        Map.put(rip, :file_present?, RipInspector.file_present?(rip.file_path, rip.output_path))

      case Map.get(job_by_rip_id, rip.id) do
        nil ->
          rip

        job ->
          Map.merge(
            rip,
            Map.take(job, [
              :status,
              :title_progress,
              :total_progress,
              :current_title,
              :current_item_name
            ])
          )
      end
    end)
  end

  defp filter_jobs(jobs, :all), do: jobs

  defp filter_jobs(jobs, :in_progress),
    do: Enum.filter(jobs, &(&1.status in [:pending, :ripping]))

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

  defp rip_title(rip),
    do:
      rip.title_name ||
        if(rip.title_index, do: "Title #{rip.title_index + 1}", else: "Unknown title")
end
