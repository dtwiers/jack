defmodule Jack.Makemkvcon.Output do
  @moduledoc """
  Output processing for makemkvcon.
  Delegates parsing to Jack.Makemkvcon.Parser and provides state accumulation.
  """

  alias Jack.Makemkvcon.{Parser, State}

  @doc """
  Parse a single line of makemkvcon output.
  Returns a struct or nil for unparseable/empty lines.
  """
  defdelegate parse_line(line), to: Parser

  @doc """
  Parse all lines from output into a list of messages.
  """
  defdelegate parse_output(output), to: Parser

  @doc """
  Accumulate state from raw makemkvcon output.
  Accepts either a binary string or a pre-parsed State struct.
  """
  def accumulate_state(output, initial_state \\ nil)
  def accumulate_state(%State{} = state, _initial_state), do: state

  def accumulate_state(output, initial_state) when is_binary(output) do
    state = initial_state || State.new()

    output
    |> String.split("\n")
    |> Enum.reduce(state, fn line, acc ->
      try do
        case Parser.parse_line(line) do
          nil -> acc
          {:unknown, _} -> acc
          message -> State.apply_message(acc, message)
        end
      rescue
        _ -> acc
      end
    end)
  end

  @doc """
  Accumulate state from a stream of parsed messages.
  """
  def accumulate_messages(messages, initial_state \\ nil) do
    state = initial_state || State.new()
    Enum.reduce(messages, state, &State.apply_message(&2, &1))
  end
end
