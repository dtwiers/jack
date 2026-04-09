defmodule JackWeb.Core.Spinner do
  @moduledoc false

  use Phoenix.Component

  attr :class, :string, default: ""
  attr :variant, :atom, values: ~w(spinner dots ring ball bars infinity)a, default: :spinner

  attr :color, :atom,
    values: ~w(primary secondary accent neutral info success warning error)a,
    default: :neutral

  attr :size, :atom,
    values: ~w(xs sm md lg xl)a,
    default: :md

  attr :rest, :global

  def spinner(assigns) do
    ~H"""
    <span
      class={["loading", color_class(@color), variant_class(@variant), size_class(@size), @class]}
      {@rest}
    />
    """
  end

  defp color_class(:primary), do: "text-primary"
  defp color_class(:secondary), do: "text-secondary"
  defp color_class(:accent), do: "text-accent"
  defp color_class(:neutral), do: "text-neutral"
  defp color_class(:info), do: "text-info"
  defp color_class(:success), do: "text-success"
  defp color_class(:warning), do: "text-warning"
  defp color_class(:error), do: "text-error"

  defp variant_class(:spinner), do: "loading-spinner"
  defp variant_class(:dots), do: "loading-dots"
  defp variant_class(:ring), do: "loading-ring"
  defp variant_class(:ball), do: "loading-ball"
  defp variant_class(:bars), do: "loading-bars"
  defp variant_class(:infinity), do: "loading-infinity"

  defp size_class(:xs), do: "loading-xs"
  defp size_class(:sm), do: "loading-sm"
  defp size_class(:md), do: "loading-md"
  defp size_class(:lg), do: "loading-lg"
  defp size_class(:xl), do: "loading-xl"
end
