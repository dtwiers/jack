defmodule Jack.Ripper.Parser.Messages.ProgressBarValues do
  @moduledoc "PRGV: progress bar values message."

  defstruct [:current, :total, :max, :normalized_current, :normalized_total]

  @type t :: %__MODULE__{
          current: non_neg_integer(),
          total: non_neg_integer(),
          max: non_neg_integer(),
          normalized_current: float(),
          normalized_total: float()
        }
end
