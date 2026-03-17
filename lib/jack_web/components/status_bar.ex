defmodule JackWeb.Components.StatusBar do
  @moduledoc """
  A LiveComponent that displays active rip job progress and drive scanning status.
  Always visible at the bottom of the screen.
  """

  use Phoenix.LiveComponent

  import JackWeb.CoreComponents

  @impl true
  def render(assigns) do
    ~H"""
    <div
      id="status-bar"
      class="fixed bottom-0 left-0 right-0 bg-base-200 border-t border-base-300 z-50"
    >
      <div class="max-w-7xl mx-auto px-4 py-2">
        <div class="flex items-center justify-between mb-1">
          <span class="text-sm font-medium" id="status-bar-title">
            {status_title(@jobs, @scanning, @loading_drive)}
          </span>
          <button
            type="button"
            class="btn btn-ghost btn-xs"
            phx-click="toggle_minimize"
            phx-target={@myself}
          >
            <.icon
              name={if @minimized, do: "hero-chevron-up", else: "hero-chevron-down"}
              class="size-4"
            />
          </button>
        </div>

        <div :if={!@minimized} class="space-y-2" id="status-bar-content">
          <div :if={@scanning} class="flex items-center gap-2 py-1 text-sm">
            <.icon name="hero-arrow-path" class="size-4 animate-spin" />
            <div class="flex-1 min-w-0">
              <div class="flex items-center gap-2">
                <span>Scanning drives...</span>
                <span
                  :if={@scanning_progress && @scanning_progress.operation_name}
                  class="text-base-content/60 truncate"
                >
                  {@scanning_progress.operation_name}
                </span>
              </div>
              <.operation_progress :if={@scanning_progress} progress={@scanning_progress} />
            </div>
          </div>

          <div :if={@loading_drive != nil} class="flex items-center gap-2 py-1 text-sm">
            <.icon name="hero-arrow-path" class="size-4 animate-spin" />
            <div class="flex-1 min-w-0">
              <div class="flex items-center gap-2">
                <span>Loading disc from drive {@loading_drive}...</span>
                <span
                  :if={@loading_progress && @loading_progress.operation_name}
                  class="text-base-content/60 truncate"
                >
                  {@loading_progress.operation_name}
                </span>
              </div>
              <.operation_progress :if={@loading_progress} progress={@loading_progress} />
            </div>
          </div>

          <%= for job <- @jobs do %>
            <div class="flex items-start gap-4 py-1">
              <div class="flex-1 min-w-0">
                <div class="flex items-center gap-2">
                  <.badge variant={status_badge_variant(job.status)} size={:xs} inverse>
                    {status_label(job.status)}
                  </.badge>
                  <span class="font-medium truncate">{job.disc_name}</span>
                </div>
                <div :if={Map.get(job, :current_title, nil)} class="text-sm text-base-content/60">
                  <% titles = Map.get(job, :titles, %{}) %>
                  <%= cond do %>
                    <% is_map(titles) and Map.has_key?(titles, "count") -> %>
                      Title {Map.get(job, :current_title, 0) + 1} of {titles["count"]}
                    <% is_list(titles) -> %>
                      Title {Enum.find_index(titles, &(&1 == Map.get(job, :current_title)))
                      |> then(&((&1 || 0) + 1))} of {length(titles)}
                    <% true -> %>
                      {}
                  <% end %>
                </div>
                <div
                  :if={job.error_message}
                  class="text-sm text-error truncate"
                  title={job.error_message}
                >
                  Rip failed - check server logs for details
                </div>
                <div
                  :if={job.status == :ripping && Map.has_key?(job, :title_progress)}
                  class="mt-1 space-y-1"
                >
                  <div
                    :if={Map.get(job, :current_item_name, nil)}
                    class="text-xs text-base-content/70 truncate"
                  >
                    {Map.get(job, :current_item_name, nil)}
                  </div>
                  <div class="flex items-center gap-1">
                    <span class="text-xs text-base-content/50 w-8">Item</span>
                    <progress
                      class="progress progress-secondary flex-1 h-3"
                      value={Map.get(job, :title_progress, 0)}
                      max="100"
                    />
                    <span class="text-xs text-base-content/60 w-8">
                      {progress = Map.get(job, :title_progress, 0)}
                      {if is_number(progress), do: "#{Float.round(progress * 1.0, 1)}%", else: "0%"}
                    </span>
                  </div>
                  <div class="flex items-center gap-1">
                    <span class="text-xs text-base-content/50 w-8">Total</span>
                    <progress
                      class="progress progress-primary flex-1 h-3"
                      value={Map.get(job, :total_progress, 0)}
                      max="100"
                    />
                    <span class="text-xs text-base-content/60 w-8">
                      {progress = Map.get(job, :total_progress, 0)}
                      {if is_number(progress), do: "#{Float.round(progress * 1.0, 1)}%", else: "0%"}
                    </span>
                  </div>
                </div>
                <div :if={job.status == :completed} class="text-sm text-success">
                  <.icon name="hero-check" class="size-4 inline" /> Completed
                </div>
              </div>

              <button
                :if={job.status in [:starting, :ripping] && Map.has_key?(job, :rip_map)}
                type="button"
                class="btn btn-error btn-sm"
                phx-click="show_cancel_modal"
                phx-value-job-id={job.id}
                phx-value-disc-name={job.disc_name}
              >
                Cancel
              </button>
            </div>
          <% end %>

          <div
            :if={@jobs == [] and not @scanning and @loading_drive == nil}
            class="text-sm text-base-content/50 py-1"
          >
            <.icon name="hero-check" class="size-4 inline mr-1" /> No active jobs
          </div>
        </div>

        <div :if={@minimized} class="text-sm text-base-content/70" id="status-bar-minimized">
          <%= if @scanning do %>
            <span class="mr-4">Scanning drives...</span>
          <% end %>

          <%= if @loading_drive != nil do %>
            <span class="mr-4">Loading drive {@loading_drive}...</span>
          <% end %>

          <%= for job <- @jobs do %>
            <span class="mr-4">{job.disc_name} - {status_label(job.status)}</span>
          <% end %>

          <%= if @jobs == [] and not @scanning and @loading_drive == nil do %>
            <span class="mr-4">Idle</span>
          <% end %>
        </div>
      </div>
    </div>
    """
  end

  defp status_title(_jobs, true, _loading_drive), do: "Scanning Drives"
  defp status_title(_jobs, _scanning, loading_drive) when loading_drive != nil, do: "Loading Disc"

  defp status_title(jobs, _scanning, _loading_drive) when jobs != [],
    do: "Active Jobs (#{length(jobs)})"

  defp status_title(_jobs, _scanning, _loading_drive), do: "Idle"

  defp status_badge_variant(:ripping), do: :info
  defp status_badge_variant(:starting), do: :warning
  defp status_badge_variant(:completed), do: :success
  defp status_badge_variant(:failed), do: :error
  defp status_badge_variant(:cancelled), do: :ghost
  defp status_badge_variant(_), do: :ghost

  defp status_label(:ripping), do: "Ripping"
  defp status_label(:starting), do: "Starting"
  defp status_label(:completed), do: "Completed"
  defp status_label(:failed), do: "Failed"
  defp status_label(:cancelled), do: "Cancelled"
  defp status_label(status), do: String.capitalize(to_string(status))

  @impl true
  def mount(socket) do
    {:ok,
     assign(socket,
       minimized: false,
       show_cancel_modal: nil,
       jobs: [],
       scanning: false,
       scanning_progress: nil,
       loading_drive: nil,
       loading_progress: nil
     )}
  end

  @impl true
  def update(assigns, socket) do
    socket =
      socket
      |> maybe_assign(assigns, :scanning)
      |> maybe_assign(assigns, :scanning_progress)
      |> maybe_assign(assigns, :loading_drive)
      |> maybe_assign(assigns, :loading_progress)
      |> maybe_assign(assigns, :jobs)
      |> maybe_assign(assigns, :show_cancel_modal)
      |> handle_job_updated(assigns[:job_updated])
      |> handle_job_deleted(assigns[:job_deleted])

    {:ok, socket}
  end

  # Only assigns the key if it was explicitly included in the parent's send_update call.
  # Uses Map.fetch so that an explicit nil value is still applied.
  defp maybe_assign(socket, assigns, key) do
    case Map.fetch(assigns, key) do
      {:ok, value} -> assign(socket, key, value)
      :error -> socket
    end
  end

  defp handle_job_updated(socket, nil), do: socket

  defp handle_job_updated(socket, job) do
    jobs = socket.assigns.jobs

    new_jobs =
      case Enum.find_index(jobs, fn j -> j.id == job.id end) do
        nil -> [job | jobs]
        index -> List.replace_at(jobs, index, job)
      end

    assign(socket, :jobs, new_jobs)
  end

  defp handle_job_deleted(socket, nil), do: socket

  defp handle_job_deleted(socket, job_id) do
    assign(socket, :jobs, Enum.reject(socket.assigns.jobs, fn j -> j.id == job_id end))
  end

  attr :progress, :map, required: true

  defp operation_progress(assigns) do
    ~H"""
    <div class="mt-1 w-64 space-y-1">
      <div :if={@progress.current_item_name} class="text-xs text-base-content/70 truncate">
        {@progress.current_item_name}
      </div>
      <div class="flex items-center gap-1">
        <span class="text-xs text-base-content/50 w-8">Item</span>
        <progress
          class="progress progress-secondary flex-1 h-3"
          value={@progress.title_progress}
          max="100"
        />
        <span class="text-xs text-base-content/60 w-8">
          {Float.round(@progress.title_progress, 1)}%
        </span>
      </div>
      <div class="flex items-center gap-1">
        <span class="text-xs text-base-content/50 w-8">Total</span>
        <progress
          class="progress progress-primary flex-1 h-3"
          value={@progress.total_progress}
          max="100"
        />
        <span class="text-xs text-base-content/60 w-8">
          {Float.round(@progress.total_progress, 1)}%
        </span>
      </div>
    </div>
    """
  end

  @impl true
  def handle_event("toggle_minimize", _params, socket) do
    {:noreply, assign(socket, :minimized, !socket.assigns.minimized)}
  end

  @impl true
  def handle_event("show_cancel_modal", %{"job-id" => job_id, "disc-name" => disc_name}, socket) do
    modal = %{job_id: job_id, disc_name: disc_name}

    send_update(JackWeb.Components.CancelJobModal,
      id: "cancel-job-modal",
      job_id: job_id,
      disc_name: disc_name,
      show: true
    )

    {:noreply, assign(socket, :show_cancel_modal, modal)}
  end
end
