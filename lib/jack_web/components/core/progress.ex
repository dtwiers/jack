defmodule JackWeb.Core.Progress do
  @moduledoc false

  use Phoenix.Component

  attr :color, :atom,
    values: ~w(primary secondary accent neutral info success warning error)a,
    default: :neutral

  attr :size, :atom,
    values: ~w(xs sm md lg xl)a,
    default: :md

  attr :value, :any, default: :indeterminate, doc: "Any number or float or nil or :indeterminate"
  attr :max, :any, default: 100
  attr :class, :any, default: ""
  attr :type, :atom, values: ~w(radial normal)a, default: :normal

  def progress(%{type: :radial} = assigns) do
    ~H"""
    <div
      class={["radial-progress", color_class(@color), @class]}
      value={@value}
      max={@max}
      style={[radial_value_style(@value), radial_size_style(@size)] |> Enum.join("; ")}
    >
      {@value}%
    </div>
    """
  end

  def progress(assigns) do
    ~H"""
    <%= if @value not in [nil, :indeterminate] do %>
      <progress class={["progress", color_class(@color), @class]} value={@value} max={@max} />
    <% else %>
      <progress class={["progress", color_class(@color), @class]} />
    <% end %>
    """
  end

  defp color_class(:primary), do: "progress-primary"
  defp color_class(:secondary), do: "progress-secondary"
  defp color_class(:accent), do: "progress-accent"
  defp color_class(:neutral), do: "progress-neutral"
  defp color_class(:info), do: "progress-info"
  defp color_class(:success), do: "progress-success"
  defp color_class(:warning), do: "progress-warning"
  defp color_class(:error), do: "progress-error"

  defp radial_value_style(value), do: "--value:#{inspect(value)}"

  defp radial_size_style(:xs), do: "--size:2rem"
  defp radial_size_style(:sm), do: "--size:4rem"
  defp radial_size_style(:md), do: "--size:5rem"
  defp radial_size_style(:lg), do: "--size:7rem"
  defp radial_size_style(:xl), do: "--size:9rem"
end
