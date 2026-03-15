defmodule Jack.Makemkvcon.Messages.StreamInformation do
  defstruct [:stream0, :stream1, :id, :code, :value]

  def maybe_new(["SINFO:" <> stream0, stream1, id, code, value]) do
    %__MODULE__{
      stream0: stream0 |> String.to_integer(),
      stream1: stream1 |> String.to_integer(),
      id: id |> String.to_integer(),
      code: code |> String.to_integer(),
      value: value
    }
  end

  def maybe_new(_value), do: nil
end
