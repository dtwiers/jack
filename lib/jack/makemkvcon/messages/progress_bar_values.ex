defmodule Jack.Makemkvcon.Messages.ProgressBarValues do
  defstruct [:current, :total, :max, :normalized_current, :normalized_total]

  def maybe_new(["PRGV:" <> current, total, max]) do
    float_max = String.to_integer(max)
    normalized_current = String.to_integer(current) / float_max
    normalized_total = String.to_integer(total) / float_max

    %__MODULE__{
      current: current |> String.to_integer(),
      total: total |> String.to_integer(),
      max: max |> String.to_integer(),
      normalized_current: normalized_current,
      normalized_total: normalized_total
    }
  end

  def maybe_new(_value), do: nil
end
