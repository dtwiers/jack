defprotocol Jack.Ripper.StateReducer do
  @moduledoc false
  alias Jack.Ripper.State

  @spec apply(t, State.t()) :: State.t()
  def apply(message, state)
end
