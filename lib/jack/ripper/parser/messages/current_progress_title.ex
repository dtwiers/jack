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

    case opts[:operation] do
      :scan ->
        update_in(
          state,
          [
            Access.key(:system),
            Access.key(:progress, %State.Progress{})
          ],
          &%{&1 | current_task: task_name}
        )

      operation when operation in [:info, :validation, :rip] ->
        ensure_operation_registered!(state, drive_index, operation)

        update_drive_progress(state, drive_index, fn progress ->
          %{progress | current_task: task_name}
        end)

      _ ->
        state
    end
  end

  defp ensure_operation_registered!(state, drive_index, expected_operation) do
    drive = Enum.find(state.system.drives, &(&1.index == drive_index))

    cond do
      is_nil(drive) ->
        raise "#{expected_operation} operation cannot update missing drive #{drive_index}"

      is_nil(drive.operation) ->
        raise "#{expected_operation} operation was not registered for drive #{drive_index}"

      expected_operation in [:info, :validation] and
          not match?(%State.InfoOperation{}, drive.operation) ->
        raise "#{expected_operation} operation expected InfoOperation for drive #{drive_index}"

      expected_operation == :rip and not match?(%State.RipOperation{}, drive.operation) ->
        raise "#{expected_operation} operation expected RipOperation for drive #{drive_index}"

      true ->
        :ok
    end
  end

  defp update_drive_progress(state, drive_index, update_fun) do
    update_in(state, [Access.key(:system), Access.key(:drives, [])], fn drives ->
      Enum.map(drives, &update_single_drive(&1, drive_index, update_fun))
    end)
  end

  defp update_single_drive(drive, drive_index, update_fun) do
    if drive.index == drive_index do
      put_in(drive.operation.progress, update_fun.(drive.operation.progress))
    else
      drive
    end
  end
end
