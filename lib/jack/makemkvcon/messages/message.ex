defmodule Jack.Makemkvcon.Messages.Message do
  defstruct [:code, :flags, :count, :message, :format, :params]

  def maybe_new(["MSG:" <> code, flags, count, message, format | params]) do
    %__MODULE__{
      code: code |> String.to_integer(),
      flags: flags |> String.to_integer(),
      count: count |> String.to_integer(),
      message: message,
      format: format,
      params: params
    }
  end

  def maybe_new(_value), do: nil
end
