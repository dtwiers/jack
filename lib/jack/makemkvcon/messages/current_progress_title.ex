defmodule Jack.Makemkvcon.Messages.CurrentProgressTitle do
  defstruct [:code, :id, :name]

  def maybe_new(["PRGC:" <> code, id, name]) do
    %__MODULE__{
      code: code |> String.to_integer(),
      id: id |> String.to_integer(),
      name: name
    }
  end

  def maybe_new(_value), do: nil
end
