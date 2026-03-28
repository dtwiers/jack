defmodule Jack.Ripper.Parser.Messages.CurrentProgressTitle do
  @moduledoc "PRGC: current progress title message."

  defstruct [:code, :id, :name]

  @type t :: %__MODULE__{
          code: non_neg_integer(),
          id: non_neg_integer(),
          name: String.t()
        }

  @spec new(map()) :: t()
  def new(%{code: code, id: id, name: name}) do
    %__MODULE__{
      code: parse_integer(code),
      id: parse_integer(id),
      name: name
    }
  end

  defp parse_integer(value) when is_binary(value) do
    case Integer.parse(value) do
      {int, _} -> int
      :error -> nil
    end
  end

  defp parse_integer(value) when is_integer(value), do: value
  defp parse_integer(_), do: nil
end

defimpl Jack.Ripper.StateReducer, for: Jack.Ripper.Parser.Messages.CurrentProgressTitle do
  alias Jack.Ripper.Parser.Messages.CurrentProgressTitle
  alias Jack.Ripper.State

  @impl true
  @doc """
  Updates the current task name in the drive's operation progress.

  Required opts:
    - `:drive_index`: The index of the drive to update progress for.
  """
  def apply(%CurrentProgressTitle{name: task_name}, state, opts) do
    drive_index = opts[:drive_index] || raise "drive_index required for CurrentProgressTitle"

    update_in(
      state,
      [
        Access.key(:system),
        Access.key(:drives, []),
        Access.at(drive_index),
        Access.key(:operation, %State.InfoOperation{progress: %State.Progress{}}),
        Access.key(:progress, %State.Progress{})
      ],
      &%{&1 | current_task: task_name}
    )
  end
end
