defmodule JackWeb.Components.DeleteRipModal do
  @moduledoc """
  Confirmation modal for deleting a persisted rip and its output file.
  """

  use Phoenix.LiveComponent

  use JackWeb.CoreComponents

  attr :rip_id, :integer, required: true
  attr :title, :string, required: true
  attr :show, :boolean, default: false

  @impl true
  def render(assigns) do
    ~H"""
    <dialog id="delete-rip-modal" class={["modal", @show && "modal-open"]}>
      <div class="modal-box max-w-md rounded-[1.5rem] border border-base-300 bg-base-100 shadow-xl">
        <div class="space-y-4">
          <div class="space-y-2">
            <.badge variant={:error} size={:xs}>Delete rip</.badge>
            <h3 class="text-xl font-semibold">Delete this rip?</h3>
            <p class="text-sm leading-6 text-base-content/70">
              This removes the database record and deletes the ripped file from disk.
            </p>
          </div>

          <div class="rounded-2xl border border-base-300/70 bg-base-200/40 px-4 py-3">
            <p class="text-xs font-semibold uppercase tracking-[0.16em] text-base-content/45">
              Target
            </p>
            <p class="mt-1 font-medium text-base-content">{@title}</p>
          </div>

          <div class="flex flex-col-reverse gap-2 sm:flex-row sm:justify-end">
            <.button type="button" variant={:ghost} phx-click="close" phx-target={@myself}>
              Cancel
            </.button>
            <.button
              id="confirm-delete-rip"
              variant={:outline}
              color={:error}
              phx-click="confirm_delete"
              phx-value-rip-id={@rip_id}
              phx-target={@myself}
            >
              <.icon name="hero-trash" class="size-4" /> Delete rip
            </.button>
          </div>
        </div>
      </div>
      <form method="dialog" class="modal-backdrop">
        <button>close</button>
      </form>
    </dialog>
    """
  end

  defp close(socket) do
    send(self(), :close_delete_rip_modal)
    assign(socket, show: false)
  end

  @impl true
  def handle_event("confirm_delete", %{"rip-id" => rip_id}, socket) do
    send(self(), {:confirm_delete_rip, String.to_integer(rip_id)})
    {:noreply, close(socket)}
  end

  @impl true
  def handle_event("close", _params, socket) do
    {:noreply, close(socket)}
  end
end
