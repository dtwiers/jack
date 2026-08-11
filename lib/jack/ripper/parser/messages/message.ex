defmodule Jack.Ripper.Parser.Messages.Message do
  @moduledoc "MSG: general message output."

  defstruct [:code, :flags, :count, :message, :format, :params]

  @type t :: %__MODULE__{
          code: non_neg_integer(),
          flags: non_neg_integer(),
          count: non_neg_integer(),
          message: String.t(),
          format: String.t(),
          params: [String.t()]
        }

  @spec new(map()) :: t()
  def new(%{
        code: code,
        flags: flags,
        count: count,
        message: message,
        format: format,
        params: params
      }) do
    %__MODULE__{
      code: parse_integer(code),
      flags: parse_integer(flags),
      count: parse_integer(count),
      message: message,
      format: format,
      params: params || []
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

defimpl Jack.Ripper.StateReducer, for: Jack.Ripper.Parser.Messages.Message do
  alias Jack.Ripper.Parser.Messages.Message
  alias Jack.Ripper.State

  # Operation status codes
  @operation_codes %{
    5011 => :completed,
    5012 => :error,
    5013 => :error,
    5014 => :error
  }

  @impl true
  @doc """
  Handles general messages, including operation status updates.

  For operation status codes (5011-5014):
    - 5011: :completed
    - 5012, 5013, 5014: :error

  Other messages are added to the system's messages list.

  Optional opts:
    - `:drive_index`: Required for operation status updates (5011-5014)
  """
  def apply(%Message{code: code, message: msg_text} = message, state, opts) do
    case @operation_codes[code] do
      nil ->
        msg_data = %{code: message.code, message: message.message, params: message.params}

        update_in(
          state,
          [
            Access.key(:system),
            Access.key(:messages, [])
          ],
          fn messages -> [msg_data | messages] end
        )

      status ->
        drive_index =
          opts[:drive_index] ||
            raise "drive_index required for Message operation status updates"

        updated_state = update_operation_state(state, drive_index, status, opts[:operation])

        if status == :error do
          update_in(
            updated_state,
            [
              Access.key(:system),
              Access.key(:errors, [])
            ],
            fn errors -> [msg_text | errors] end
          )
        else
          updated_state
        end
    end
    |> open_scan(opts)
  end

  defp open_scan(state, opts) do
    operation = Keyword.get(opts, :operation, nil)

    if operation == :scan do
      put_in(
        state,
        [:system, :status] |> Enum.map(&Access.key(&1)),
        :in_progress
      )
    else
      state
    end
  end

  defp update_operation(nil, _status) do
    %State.InfoOperation{progress: %State.Progress{}}
  end

  defp update_operation(%State.InfoOperation{} = operation, _status) do
    operation
  end

  defp update_operation(%State.RipOperation{} = operation, _status) do
    operation
  end

  defp update_operation(_operation, _status) do
    %State.InfoOperation{progress: %State.Progress{}}
  end

  defp update_operation_state(state, _drive_index, _status, :scan), do: state

  defp update_operation_state(state, drive_index, status, kind) do
    case State.get_drive_by_index(state, drive_index) do
      nil ->
        State.SystemScan.add_drive(
          %State.Drive{
            index: drive_index,
            status: :not_attached,
            operation: operation_for_kind(kind)
          },
          state
        )

      drive ->
        State.update_drive_by_index(state, drive_index, fn current_drive ->
          %{current_drive | operation: update_operation(drive.operation, status)}
        end)
    end
  end

  defp operation_for_kind(:rip), do: %State.RipOperation{progress: %State.Progress{}}
  defp operation_for_kind(_kind), do: %State.InfoOperation{progress: %State.Progress{}}
end
