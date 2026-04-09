defmodule JackWeb.Core.Button do
  @moduledoc false

  use Phoenix.Component
  import JackWeb.Core.Icon

  @doc """
  Renders a button with navigation support.
  """
  attr :rest, :global, include: ~w(href navigate patch method download name value disabled)
  attr :class, :string, default: ""

  attr :variant, :atom,
    values: ~w(default active soft outline dash ghost link)a,
    default: :default

  attr :color, :atom,
    values: ~w(default neutral primary secondary accent info success warning error)a,
    default: :default

  attr :size, :atom, values: ~w(xs sm md lg)a, default: :md

  attr :wide?, :boolean, default: false
  attr :block?, :boolean, default: false
  attr :circle?, :boolean, default: false
  attr :loading?, :boolean, default: false

  attr :icon, :string, default: ""
  attr :icon_right, :string, default: ""

  slot :inner_block, required: true

  def button(%{rest: rest} = assigns) do
    if rest[:href] || rest[:navigate] || rest[:patch] do
      ~H"""
      <.link class={calculate_classes(assigns)} {@rest}>
        <%= if @loading? do %>
          <.icon name="hero-arrow-path" class="size-4 mr-2 motion-safe:animate-spin" />
        <% else %>
          <.icon :if={String.starts_with?(@icon, "hero-")} name={@icon} class="size-4 mr-2" />
        <% end %>
        {render_slot(@inner_block)}
        <.icon :if={String.starts_with?(@icon_right, "hero-")} name={@icon_right} class="size-4 ml-2" />
      </.link>
      """
    else
      ~H"""
      <button class={calculate_classes(assigns)} {@rest}>
        <%= if @loading? do %>
          <.icon name="hero-arrow-path" class="size-4 mr-2 motion-safe:animate-spin" />
        <% else %>
          <.icon :if={String.starts_with?(@icon, "hero-")} name={@icon} class="size-4 mr-2" />
        <% end %>
        {render_slot(@inner_block)}
        <.icon :if={String.starts_with?(@icon_right, "hero-")} name={@icon_right} class="size-4 ml-2" />
      </button>
      """
    end
  end

  defp calculate_classes(
         %{
           variant: variant,
           class: class,
           size: size,
           color: color,
           wide?: wide?,
           block?: block?,
           circle?: circle?,
           loading?: loading?
         } = assigns
       ) do
    disabled? =
      Map.get(assigns, :disabled, false)
      |> case do
        false -> false
        "false" -> false
        _ -> true
      end

    [
      "btn",
      variant_class(variant),
      color_class(color),
      size_class(size),
      if(wide?, do: "btn-wide", else: ""),
      if(block?, do: "btn-block", else: ""),
      if(circle?, do: "btn-circle", else: ""),
      if(loading?, do: "btn-disabled", else: ""),
      if(disabled?, do: "btn-disabled", else: ""),
      class
    ]
    |> Enum.reject(fn c -> c == "" end)
    |> Enum.join(" ")
  end

  defp variant_class(:default), do: ""
  defp variant_class(:active), do: "btn-active"
  defp variant_class(:soft), do: "btn-soft"
  defp variant_class(:outline), do: "btn-outline"
  defp variant_class(:dash), do: "btn-dash"
  defp variant_class(:ghost), do: "btn-ghost"
  defp variant_class(:link), do: "btn-link"

  defp color_class(:default), do: ""
  defp color_class(:neutral), do: "btn-neutral"
  defp color_class(:primary), do: "btn-primary"
  defp color_class(:secondary), do: "btn-secondary"
  defp color_class(:accent), do: "btn-accent"
  defp color_class(:info), do: "btn-info"
  defp color_class(:success), do: "btn-success"
  defp color_class(:warning), do: "btn-warning"
  defp color_class(:error), do: "btn-error"

  defp size_class(:xs), do: "btn-xs"
  defp size_class(:sm), do: "btn-sm"
  defp size_class(:md), do: "btn-md"
  defp size_class(:lg), do: "btn-lg"
  defp size_class(:xl), do: "btn-xl"
end
