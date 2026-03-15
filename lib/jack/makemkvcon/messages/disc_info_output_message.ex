defmodule Jack.Makemkvcon.Messages.DiscInfoOutputMessage do
  defstruct [:count]

  def maybe_new(["TCOUNT:" <> count]) do
    %__MODULE__{count: String.to_integer(count)}
  end

  def maybe_new(_value), do: nil
end
