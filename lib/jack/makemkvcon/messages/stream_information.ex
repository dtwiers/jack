defmodule Jack.Makemkvcon.Messages.StreamInformation do
  @moduledoc "SINFO: stream information message."

  defstruct [:stream0, :stream1, :id, :code, :value]

  @type t :: %__MODULE__{
          stream0: non_neg_integer(),
          stream1: non_neg_integer(),
          id: non_neg_integer(),
          code: non_neg_integer(),
          value: String.t()
        }
end
