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

  @spec new(map()) :: t()
  def new(%{current: current, total: total, max: max} = params) do
    %__MODULE__{
      current: parse_integer(current),
      total: parse_integer(total),
      max: parse_integer(max),
      normalized_current: parse_float(params[:normalized_current]),
      normalized_total: parse_float(params[:normalized_total])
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

  defp parse_float(value) when is_binary(value) do
    case Float.parse(value) do
      {float, _} -> float
      :error -> nil
    end
  end

  defp parse_float(value) when is_float(value), do: value
  defp parse_float(_), do: nil
end

defimpl Jack.Ripper.StateReducer, for: Jack.Ripper.Parser.Messages.ProgressBarValues do
  alias Jack.Ripper.Parser.Messages.ProgressBarValues
  alias Jack.Ripper.State

  @impl true
  @doc """
  Updates progress values in the drive's operation progress.

  Required opts:
    - `:drive_index`: The index of the drive to update progress for.
  """
  def apply(%ProgressBarValues{current: current, total: total, max: max}, state, opts) do
    drive_index = opts[:drive_index] || raise "drive_index required for ProgressBarValues"

    update_in(
      state,
      [
        Access.key(:system),
        Access.key(:drives, []),
        Access.at(drive_index),
        Access.key(:operation, %State.InfoOperation{progress: %State.Progress{}}),
        Access.key(:progress, %State.Progress{})
      ],
      &%{&1 | current_progress: current, total_progress: total, max: max}
    )
  end
end
