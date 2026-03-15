defmodule Jack.Makemkvcon.Messages.TotalProgressTitle do
  defstruct [:code, :id, :name]

  def maybe_new(["PRGT:" <> code, id, name]) do
    %__MODULE__{
      code: code |> String.to_integer(),
      id: id |> String.to_integer(),
      name: name
    }
  end

  def maybe_new(_value), do: nil
end
