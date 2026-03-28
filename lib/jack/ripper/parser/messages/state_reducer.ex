defprotocol Jack.Ripper.StateReducer do
  @moduledoc false
  alias Jack.Ripper.State

  @spec apply(t, State.t(), keyword()) :: State.t()
  def apply(message, state, opts \\ [])
end
