defmodule JackWeb.Components.CancelJobModal do
  @moduledoc """
  A LiveComponent modal that asks the user what to do when cancelling a rip job.
  """

  use Phoenix.LiveComponent

  import JackWeb.CoreComponents

  alias Jack.Makemkvcon.RipManager

  attr :job_id, :string, required: true
  attr :disc_name, :string, required: true
  attr :show, :boolean, default: false

  def render(assigns) do
    ~H"""
    <dialog id="cancel-job-modal" class={"modal #{if @show, do: "modal-open"}"}>
      <div class="modal-box max-w-sm">
        <h3 class="font-bold text-lg">Cancel Rip</h3>
        <p class="py-4">
          What would you like to do with the rip of "<span class="font-medium">{@disc_name}</span>"?
        </p>

        <div class="flex flex-col gap-2 mt-2">
          <.button
            type="button"
            variant="danger"
            size="sm"
            class="w-full"
            phx-click="delete_job"
            phx-value-job-id={@job_id}
            phx-target={@myself}
          >
            <.icon name="hero-trash" class="size-4" /> Delete Files & Record
          </.button>

          <.button
            type="button"
            variant="warning"
            size="sm"
            class="w-full"
            phx-click="cancel_job"
            phx-value-job-id={@job_id}
            phx-target={@myself}
          >
            <.icon name="hero-x-mark" class="size-4" /> Keep Files, Cancel Rip
          </.button>

          <.button
            type="button"
            variant="ghost"
            size="sm"
            class="w-full"
            phx-click="close"
            phx-target={@myself}
          >
            Keep Ripping
          </.button>
        </div>
      </div>
      <form method="dialog" class="modal-backdrop">
        <button>close</button>
      </form>
    </dialog>
    """
  end

  defp close(socket) do
    send_update(JackWeb.Components.StatusBar, id: "status-bar", show_cancel_modal: nil)
    assign(socket, show: false)
  end

  @impl true
  def handle_event("cancel_job", %{"job-id" => job_id}, socket) do
    RipManager.cancel_rip(job_id)
    {:noreply, close(socket)}
  end

  @impl true
  def handle_event("delete_job", %{"job-id" => job_id}, socket) do
    RipManager.delete_rip(job_id)
    {:noreply, close(socket)}
  end

  @impl true
  def handle_event("close", _params, socket) do
    {:noreply, close(socket)}
  end
end
