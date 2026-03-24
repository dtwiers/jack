defmodule Jack.Ripper.Parser.Messages.DiscInfoOutputMessage do
  @moduledoc "TCOUNT: disc title count message."

  defstruct [:count]

  @type t :: %__MODULE__{count: non_neg_integer()}
end
