defmodule Jack.Ripper.Parser.Messages.CurrentProgressTitle do
  @moduledoc "PRGC: current progress title message."

  defstruct [:code, :id, :name]

  @type t :: %__MODULE__{
          code: non_neg_integer(),
          id: non_neg_integer(),
          name: String.t()
        }
end
