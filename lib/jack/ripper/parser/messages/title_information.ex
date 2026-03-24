defmodule Jack.Ripper.Parser.Messages.TitleInformation do
  @moduledoc "TINFO: title information message."

  defstruct [:title, :id, :code, :value]

  @type t :: %__MODULE__{
          title: non_neg_integer(),
          id: non_neg_integer(),
          code: non_neg_integer(),
          value: String.t()
        }
end
