defmodule JackWeb.Components.StatusBar do
  @moduledoc """
  A LiveComponent that displays active rip job progress.
  """

  use Phoenix.LiveComponent

  import JackWeb.CoreComponents

  attr :jobs, :list, required: true
  attr :minimized, :boolean, default: false

  def render(assigns) do
    ~H"""
    <div
      id="status-bar"
      class="fixed bottom-0 left-0 right-0 bg-base-200 border-t border-base-300 z-50"
    >
      <div :if={@jobs != []} class="max-w-7xl mx-auto px-4 py-2">
        <div class="flex items-center justify-between mb-1">
          <span class="text-sm font-medium">Active Jobs ({length(@jobs)})</span>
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

        <div :if={!@minimized} class="space-y-2">
          <%= for job <- @jobs do %>
            <.job_item job={job} />
          <% end %>
        </div>

        <div :if={@minimized} class="text-sm text-base-content/70">
          <%= for job <- @jobs do %>
            <span class="mr-4">{job.disc_name} - {status_label(job.status)}</span>
          <% end %>
        </div>
      </div>

      <div :if={@jobs == []} class="h-0"></div>
    </div>
    """
  end

  attr :job, :map, required: true

  defp job_item(assigns) do
    ~H"""
    <div class="flex items-center gap-4 py-1">
      <div class="flex-1 min-w-0">
        <div class="flex items-center gap-2">
          <span class={"badge badge-sm #{status_badge_color(@job.status)}"}>
            {status_label(@job.status)}
          </span>
          <span class="font-medium truncate">{@job.disc_name}</span>
        </div>
        <div :if={@job.current_title} class="text-sm text-base-content/60">
          Title {@job.current_title} of {length(@job.titles)}
        </div>
      </div>

      <div class="w-32">
        <progress
          class="progress progress-primary"
          value={@job.total_progress}
          max="100"
        >
          {Float.round(@job.total_progress, 1)}%
        </progress>
        <div class="text-xs text-base-content/60 text-center">
          {Float.round(@job.total_progress, 1)}%
        </div>
      </div>
    </div>
    """
  end

  defp status_badge_color(:ripping), do: "badge-info"
  defp status_badge_color(:starting), do: "badge-warning"
  defp status_badge_color(:completed), do: "badge-success"
  defp status_badge_color(:failed), do: "badge-error"
  defp status_badge_color(_), do: "badge-ghost"

  defp status_label(:ripping), do: "Ripping"
  defp status_label(:starting), do: "Starting"
  defp status_label(:completed), do: "Completed"
  defp status_label(:failed), do: "Failed"
  defp status_label(status), do: String.capitalize(to_string(status))

  @impl true
  def mount(socket) do
    {:ok, assign(socket, minimized: false)}
  end

  @impl true
  def update(assigns, socket) do
    {:ok, assign(socket, assigns)}
  end

  @impl true
  def handle_event("toggle_minimize", _params, socket) do
    {:noreply, assign(socket, :minimized, !socket.assigns.minimized)}
  end
end
