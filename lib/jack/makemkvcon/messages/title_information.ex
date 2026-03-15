defmodule Jack.Makemkvcon.Messages.TitleInformation do
  defstruct [:title, :id, :code, :value]

  def maybe_new(["TINFO:" <> title, id, code, value]) do
    %__MODULE__{
      title: title |> String.to_integer(),
      id: id |> String.to_integer(),
      code: code |> String.to_integer(),
      value: value
    }
  end

  def maybe_new(_value), do: nil
end
