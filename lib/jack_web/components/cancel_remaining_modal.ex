defmodule JackWeb.Components.CancelRemainingModal do
  @moduledoc false

  use Phoenix.Component
  use JackWeb.CoreComponents

  attr :submission_id, :string, required: true
  attr :cancel_indexes, :list, required: true
  attr :active_indexes, :list, required: true

  def cancel_remaining_modal(assigns) do
    assigns = assign(assigns, :cancel_count, length(assigns.cancel_indexes))

    ~H"""
    <dialog id="cancel-remaining-modal" class="modal modal-open">
      <div class="modal-box max-w-lg rounded-[1.5rem] border border-base-300 bg-base-100 shadow-xl">
        <div class="space-y-5">
          <div class="space-y-2">
            <.badge variant={:warning} size={:xs}>Cancel queued titles</.badge>
            <h2 class="text-xl font-semibold">Cancel the remaining titles?</h2>
            <p class="text-sm leading-6 text-base-content/70">
              This affects only queued titles from this submission. Active hardware work will continue.
            </p>
          </div>

          <section
            id="cancel-remaining-cancel-list"
            class="rounded-2xl border border-warning/25 bg-warning/5 px-4 py-3"
          >
            <h3 class="text-xs font-semibold uppercase tracking-[0.16em] text-base-content/55">
              Will cancel ({@cancel_count})
            </h3>
            <p :if={@cancel_indexes == []} class="mt-2 text-sm text-base-content/65">
              No queued titles are eligible to cancel.
            </p>
            <ul
              :if={@cancel_indexes != []}
              id="cancel-remaining-title-indexes"
              class="mt-2 flex flex-wrap gap-2"
            >
              <li
                :for={index <- @cancel_indexes}
                class="rounded-full border border-warning/25 bg-base-100 px-3 py-1 text-sm font-medium"
              >
                Title {index}
              </li>
            </ul>
          </section>

          <section
            id="cancel-remaining-active-list"
            class="rounded-2xl border border-base-300 bg-base-200/40 px-4 py-3"
          >
            <h3 class="text-xs font-semibold uppercase tracking-[0.16em] text-base-content/55">
              Remain untouched: validating, ripping, or cancelling
            </h3>
            <p :if={@active_indexes == []} class="mt-2 text-sm text-base-content/65">
              No active title operations.
            </p>
            <ul :if={@active_indexes != []} class="mt-2 flex flex-wrap gap-2">
              <li
                :for={index <- @active_indexes}
                class="rounded-full border border-base-300 bg-base-100 px-3 py-1 text-sm font-medium"
              >
                Title {index}
              </li>
            </ul>
          </section>

          <div class="flex flex-col-reverse gap-2 sm:flex-row sm:justify-end">
            <.button
              id="close-cancel-remaining"
              type="button"
              variant={:ghost}
              phx-click="close_cancel_remaining"
            >
              Keep titles
            </.button>
            <.button
              id="confirm-cancel-remaining"
              type="button"
              color={:error}
              phx-click="cancel_remaining"
              phx-value-submission-id={@submission_id}
              disabled={@cancel_count == 0}
            >
              <.icon name="hero-x-mark" class="size-4" /> Cancel {@cancel_count} queued titles
            </.button>
          </div>
        </div>
      </div>
      <button class="modal-backdrop" type="button" phx-click="close_cancel_remaining">
        Close cancellation preview
      </button>
    </dialog>
    """
  end
end
