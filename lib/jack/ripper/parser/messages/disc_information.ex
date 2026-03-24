defmodule Jack.Ripper.Parser.Messages.DiscInformation do
  @moduledoc "CINFO: disc information message."

  defstruct [:id, :code, :value]

  @type t :: %__MODULE__{
          id: non_neg_integer(),
          code: non_neg_integer(),
          value: String.t()
        }
end
