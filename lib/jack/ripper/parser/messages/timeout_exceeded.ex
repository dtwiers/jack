defmodule Jack.Ripper.Parser.Messages.TimeoutExceeded do
  @moduledoc "Process exceeded timeout while streaming makemkvcon output."

  defstruct [:timeout]

  @type t :: %__MODULE__{timeout: non_neg_integer()}

  @spec new(map()) :: t()
  def new(%{timeout: timeout}) when is_integer(timeout) do
    %__MODULE__{timeout: timeout}
  end

  def new(%{timeout: timeout}) when is_binary(timeout) do
    %__MODULE__{timeout: String.to_integer(timeout)}
  end
end

defimpl Jack.Ripper.StateReducer, for: Jack.Ripper.Parser.Messages.TimeoutExceeded do
  alias Jack.Ripper.Parser.Messages.TimeoutExceeded

  def apply(%TimeoutExceeded{timeout: timeout}, state, _opts) do
    {state, _} =
      get_and_update_in(
        state,
        [
          Access.key(:system),
          Access.key(:errors, [])
        ],
        fn errors ->
          {["makemkvcon process timed out after #{timeout}ms" | errors], errors}
        end
      )

    state
  end
end
