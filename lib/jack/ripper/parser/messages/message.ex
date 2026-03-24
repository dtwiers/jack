defmodule Jack.Ripper.Parser.Messages.Message do
  @moduledoc "MSG: general message output."

  defstruct [:code, :flags, :count, :message, :format, :params]

  @type t :: %__MODULE__{
          code: non_neg_integer(),
          flags: non_neg_integer(),
          count: non_neg_integer(),
          message: String.t(),
          format: String.t(),
          params: [String.t()]
        }
end
