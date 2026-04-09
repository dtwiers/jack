defmodule JackWeb.Core.Badge do
  @moduledoc false

  use Phoenix.Component
  import JackWeb.Core.Icon

  @doc """
  Renders a theme-aware badge for semantic status and metadata labels.

  Use `variant` to communicate meaning consistently across the app, `size`
  to adapt density, and `inverse` when a stronger solid treatment is needed.

  ## Examples

      <.badge variant={:success}>Completed</.badge>
      <.badge variant={:warning} size={:xs}>Pending</.badge>
      <.badge variant={:primary} inverse icon="hero-sparkles">HDR</.badge>
  """
  attr :variant, :atom,
    default: :ghost,
    values: [:primary, :secondary, :neutral, :info, :success, :warning, :error, :ghost],
    doc: "semantic visual treatment"

  attr :size, :atom,
    default: :sm,
    values: [:xs, :sm, :md],
    doc: "badge density and font sizing"

  attr :inverse, :boolean,
    default: false,
    doc: "uses a solid semantic fill instead of a softer surface"

  attr :icon, :string,
    default: nil,
    doc: "optional hero icon name rendered before the label"

  attr :class, :any, default: []

  attr :rest, :global, doc: "additional HTML attributes for the badge element"

  slot :inner_block, required: true, doc: "badge label"

  def badge(assigns) do
    ~H"""
    <span
      class={[
        badge_base_classes(),
        badge_size_classes(@size),
        badge_variant_classes(@variant, @inverse),
        @class
      ]}
      {@rest}
    >
      <.icon :if={@icon} name={@icon} class={badge_icon_classes(@size)} />
      {render_slot(@inner_block)}
    </span>
    """
  end

  defp badge_base_classes do
    "inline-flex items-center gap-1.5 rounded-md border font-semibold uppercase tracking-[0.14em] ring-1 ring-inset whitespace-nowrap"
  end

  defp badge_size_classes(:xs), do: "min-h-5 px-2 py-0.5 text-[0.62rem]"
  defp badge_size_classes(:sm), do: "min-h-6 px-2.5 py-1 text-[0.68rem]"
  defp badge_size_classes(:md), do: "min-h-7 px-3 py-1.5 text-[0.76rem]"

  defp badge_icon_classes(:xs), do: "size-3"
  defp badge_icon_classes(:sm), do: "size-3.5"
  defp badge_icon_classes(:md), do: "size-4"

  defp badge_variant_classes(:primary, true),
    do: "border-primary bg-primary text-primary-content ring-primary/35"

  defp badge_variant_classes(:secondary, true),
    do: "border-secondary bg-secondary text-secondary-content ring-secondary/35"

  defp badge_variant_classes(:neutral, true),
    do: "border-neutral bg-neutral text-neutral-content ring-neutral/30"

  defp badge_variant_classes(:info, true),
    do: "border-info bg-info text-info-content ring-info/35"

  defp badge_variant_classes(:success, true),
    do: "border-success bg-success text-success-content ring-success/35"

  defp badge_variant_classes(:warning, true),
    do: "border-warning bg-warning text-warning-content ring-warning/35"

  defp badge_variant_classes(:error, true),
    do: "border-error bg-error text-error-content ring-error/35"

  defp badge_variant_classes(:ghost, true),
    do: "border-base-300 bg-base-300 text-base-content ring-base-300/80"

  defp badge_variant_classes(:primary, false),
    do: "border-primary/20 bg-primary/10 text-primary ring-primary/10"

  defp badge_variant_classes(:secondary, false),
    do: "border-secondary/20 bg-secondary/10 text-secondary ring-secondary/10"

  defp badge_variant_classes(:neutral, false),
    do: "border-neutral/15 bg-neutral/10 text-base-content/75 ring-neutral/10"

  defp badge_variant_classes(:info, false), do: "border-info/20 bg-info/10 text-info ring-info/10"

  defp badge_variant_classes(:success, false),
    do: "border-success/20 bg-success/10 text-success ring-success/10"

  defp badge_variant_classes(:warning, false),
    do: "border-warning/20 bg-warning/12 text-warning ring-warning/10"

  defp badge_variant_classes(:error, false),
    do: "border-error/20 bg-error/10 text-error ring-error/10"

  defp badge_variant_classes(:ghost, false),
    do: "border-base-300 bg-base-200/80 text-base-content/65 ring-base-300/70"
end
