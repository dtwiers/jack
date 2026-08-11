defmodule Jack.Ripper.Parser.Messages.DiscInfoOutputMessage do
  @moduledoc "TCOUNT: disc title count message."

  defstruct [:count]

  @type t :: %__MODULE__{count: non_neg_integer()}

  @spec new(map()) :: t()
  def new(%{count: count}) when is_binary(count) do
    %__MODULE__{count: String.to_integer(count)}
  end

  def new(%{count: count}) when is_integer(count) do
    %__MODULE__{count: count}
  end
end

defimpl Jack.Ripper.StateReducer, for: Jack.Ripper.Parser.Messages.DiscInfoOutputMessage do
  alias Jack.Ripper.Parser.Messages.DiscInfoOutputMessage
  alias Jack.Ripper.State

  @impl true
  @doc """
  Updates the disc title count for the specified drive.

  Required opts:
    - `:drive_index`: The index of the drive containing the disc.
  """
  def apply(%DiscInfoOutputMessage{count: count}, state, opts) do
    drive_index = opts[:drive_index] || raise "drive_index required for DiscInfoOutputMessage"

    case State.get_drive_by_index(state, drive_index) do
      nil ->
        state

      _drive ->
        State.update_drive_by_index(state, drive_index, fn drive ->
          disc = drive.disc || %State.Disc{attributes: %{}, titles: %{}}
          %{drive | disc: %{disc | attributes: Map.put(disc.attributes, :title_count, count)}}
        end)
    end
  end
end
