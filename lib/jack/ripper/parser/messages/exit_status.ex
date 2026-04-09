defmodule Jack.Ripper.Parser.Messages.ExitStatus do
  @moduledoc "Exit status from makemkvcon process."

  defstruct [:code]

  @type t :: %__MODULE__{code: non_neg_integer()}

  @spec new(map()) :: t()
  def new(%{code: code}) when is_binary(code) do
    %__MODULE__{code: String.to_integer(code)}
  end

  def new(%{code: code}) when is_integer(code) do
    %__MODULE__{code: code}
  end
end

defimpl Jack.Ripper.StateReducer, for: Jack.Ripper.Parser.Messages.ExitStatus do
  alias Jack.Ripper.Parser.Messages.ExitStatus
  alias Jack.Ripper.State

  def apply(%ExitStatus{code: 0}, state, opts) do
    drive_index = opts[:drive_index] || raise "drive_index required for ExitStatus"

    update_in(
      state,
      [
        Access.key(:system),
        Access.key(:drives, []),
        Access.at(drive_index)
      ],
      fn
        nil -> %State.Drive{index: drive_index, status: :not_attached}
        drive -> %{drive | operation: nil}
      end
    )
  end

  def apply(%ExitStatus{code: code}, state, opts) do
    drive_index = opts[:drive_index] || raise "drive_index required for ExitStatus"
    error_msg = "makemkvcon exited with code #{code}"

    state
    |> update_in(
      [
        Access.key(:system),
        Access.key(:errors, [])
      ],
      fn errors -> [error_msg | errors] end
    )
    |> update_in(
      [
        Access.key(:system),
        Access.key(:drives, []),
        Access.at(drive_index)
      ],
      fn
        nil -> %State.Drive{index: drive_index, status: :not_attached}
        drive -> %{drive | operation: nil}
      end
    )
  end
end
