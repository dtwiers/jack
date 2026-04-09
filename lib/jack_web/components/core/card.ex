defmodule JackWeb.Core.Card do
  @moduledoc false

  use Phoenix.Component

  attr :sticky, :boolean, default: false
  attr :level, :integer, values: [1, 2, 3], default: 2
  attr :class, :string, default: ""
  slot :inner_block
  slot :title

  def card(assigns) do
    ~H"""
    <div class={[
      level_class(@level),
      "rounded-lg py-4 px-6",
      if(@sticky, do: "sticky top-0", else: ""),
      @class
    ]}>
      {render_slot(@title)}
      {render_slot(@inner_block)}
    </div>
    """
  end

  defp level_class(1), do: "bg-base-100"
  defp level_class(2), do: "bg-base-200"
  defp level_class(3), do: "bg-base-300"
end
