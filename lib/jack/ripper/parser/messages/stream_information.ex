defmodule Jack.Ripper.Parser.Messages.StreamInformation do
  @moduledoc "SINFO: stream information message."

  defstruct [:title_index, :stream_index, :id, :code, :value]

  @type t :: %__MODULE__{
          title_index: non_neg_integer(),
          stream_index: non_neg_integer(),
          id: non_neg_integer(),
          code: non_neg_integer(),
          value: String.t()
        }
end
