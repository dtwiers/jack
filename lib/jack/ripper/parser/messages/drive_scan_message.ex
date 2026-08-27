defmodule Jack.Ripper.Parser.Messages.DriveScanMessage do
  @moduledoc "DRV: drive scan message."

  defstruct [:index, :status, :flags, :disc_type, :device_name, :drive_name, :disc_name]

  @type status :: :empty | :open | :closed | :loading | :not_attached
  @type disc_type :: :cd | :dvd | :blu_ray | nil

  @type t :: %__MODULE__{
          index: non_neg_integer(),
          status: status(),
          flags: non_neg_integer(),
          disc_type: disc_type(),
          device_name: String.t() | nil,
          drive_name: String.t() | nil,
          disc_name: String.t() | nil
        }

  @spec new(map()) :: t()
  def new(%{
        index: index,
        status: status,
        flags: flags,
        disc_type: disc_type,
        device_name: device_name,
        drive_name: drive_name,
        disc_name: disc_name
      }) do
    %__MODULE__{
      index: parse_integer(index),
      status: parse_status(status),
      flags: parse_integer(flags),
      disc_type: parse_disc_type(disc_type),
      device_name: device_name,
      drive_name: drive_name,
      disc_name: disc_name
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

  defp parse_status("0"), do: :empty
  defp parse_status("1"), do: :open
  defp parse_status("2"), do: :closed
  defp parse_status("3"), do: :loading
  defp parse_status("4"), do: :not_attached
  defp parse_status(status) when is_atom(status), do: status
  defp parse_status(_), do: nil

  defp parse_disc_type(""), do: nil
  defp parse_disc_type("0"), do: nil
  defp parse_disc_type("1"), do: :cd
  defp parse_disc_type("2"), do: :dvd
  defp parse_disc_type("3"), do: :blu_ray
  defp parse_disc_type(disc_type) when is_atom(disc_type), do: disc_type
  defp parse_disc_type(_), do: nil
end

defimpl Jack.Ripper.StateReducer, for: Jack.Ripper.Parser.Messages.DriveScanMessage do
  alias Jack.Ripper.Parser.Messages.DriveScanMessage
  alias Jack.Ripper.State.Disc
  alias Jack.Ripper.State.Drive

  def apply(%DriveScanMessage{} = message, state, _opts) do
    drive = %Drive{
      index: message.index,
      status: message.status,
      device_name: message.device_name,
      drive_name: message.drive_name,
      disc:
        if(message.disc_type,
          do: %Disc{disc_type: message.disc_type, name: message.disc_name},
          else: nil
        )
    }

    update_in(
      state,
      [
        Access.key(:system),
        Access.key(:drives, [])
      ],
      fn drives ->
        case Enum.find_index(drives, fn d -> d.index == message.index end) do
          nil ->
            [drive | drives]

          idx ->
            current_drive = Enum.at(drives, idx)
            List.replace_at(drives, idx, %{drive | operation: current_drive.operation})
        end
      end
    )
  end
end
