defmodule Jack.Makemkvcon.Messages.DiscInformation do
  defstruct [:id, :code, :value]

  def maybe_new(["CINFO:" <> id, code, value]) do
    %__MODULE__{
      id: id |> String.to_integer(),
      code: code |> String.to_integer(),
      value: value
    }
  end

  def maybe_new(_value), do: nil
end

