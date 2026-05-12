defmodule JackWeb.Components.StatusCard do
  @moduledoc false

  use Phoenix.Component
  use JackWeb.CoreComponents

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :in_progress?, :boolean, default: false
  attr :current_status, :string, default: "Idle"

  attr :variant, :atom,
    values: [:full, :inline, :minimized],
    default: :full

  attr :show_total?, :boolean, default: true

  attr :current_progress, :any,
    default: :indeterminate,
    doc: "Any float/integer, nil, or :indeterminate"

  attr :total_progress, :any,
    default: :indeterminate,
    doc: "Any float/integer, nil, or indeterminate"

  slot :status_icon

  def status_card(assigns) do
    assigns =
      assigns
      |> assign(:current_progress, format_float(assigns.current_progress))
      |> assign(:total_progress, format_float(assigns.total_progress))

    ~H"""
    <div
      :if={@variant == :minimized}
      id={"status-card-#{@id}"}
      class="relative flex flex-row justify-between border border-base-content/30 rounded-lg text-base-content h-0"
    >
      <div class="absolute -top-5 flex flex-row justify-between w-full">
        <div class="flex flex-row gap-4 items-center ml-2 justify-between w-64">
          <h2 class="font-sans font-semibold bg-base-300 p-2">
            {@title}
          </h2>
          <div :if={!@in_progress?} class="bg-base-300 -mt-1">
            {render_slot(@status_icon)}
          </div>
          <div :if={@in_progress?} class="bg-base-300">
            <.spinner variant={:ring} color={:primary} size={:md} />
          </div>
        </div>
        <.button
          type="button"
          phx-click="expand"
          phx-value-id={@id}
          circle?
          size={:xs}
          variant={:outline}
          class="bg-base-300 mr-4 mt-2"
        >
          <.icon name="hero-chevron-down" />
        </.button>
      </div>
    </div>
    <div
      :if={@variant == :full}
      id={"status-card-#{@id}"}
      class="relative flex flex-col gap-0 border border-base-content/30 border-2 rounded-lg text-base-content"
    >
      <div class="absolute -top-5 px-2 flex flex-row justify-between w-full">
        <h2 class="font-sans font-semibold bg-base-300 p-2">
          {@title}
        </h2>
        <.button
          type="button"
          phx-click="collapse"
          phx-value-id={@id}
          circle?
          size={:xs}
          variant={:outline}
          class="bg-base-300 mr-2 mt-2"
        >
          <.icon name="hero-chevron-up" />
        </.button>
      </div>
      <div class="flex flex-row justify-between z-10 h-16 m-2 mb-0 mt-3 items-center">
        <div :if={@in_progress?} class="flex flex-col gap-2 items-center shrink-0 grow-1">
          <span class="shrink-0">
            {@current_status}...
          </span>
          <div class="flex flex-row gap-x-2 w-full pr-2 items-center">
            <.progress
              color={:accent}
              size={:md}
              value={@current_progress}
            />
            <div :if={@current_progress != :indeterminate} class="w-12">
              {@current_progress}%
            </div>
          </div>
        </div>
        <span :if={!@in_progress?} class="flex flex-row gap-2 items-center">
          {render_slot(@status_icon)}
          {@current_status}
        </span>
        <.button
          :if={@in_progress?}
          size={:md}
          variant={:outline}
          circle?
          color={:error}
          phx-click="cancel_job"
          phx-value-id={@id}
        >
          <.icon name="hero-x-mark" class="size-4" />
        </.button>
      </div>

      <div :if={@show_total?} class="flex flex-row gap-2 w-full px-2 items-center">
        <.progress
          color={:primary}
          size={:lg}
          class="flex grow w-full"
          value={@total_progress}
        />
        <div :if={@total_progress != :indeterminate} class="w-12">
          {@total_progress}%
        </div>
      </div>
    </div>
    """
  end

  defp format_float(:indeterminate), do: :indeterminate
  defp format_float(nil), do: :indeterminate

  defp format_float(float) when is_float(float) do
    :erlang.float_to_binary(float, [{:decimals, 1}])
  end
end
