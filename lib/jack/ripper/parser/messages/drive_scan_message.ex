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
end

defimpl Jack.Ripper.StateReducer, for: Jack.Ripper.Parser.Messages.DriveScanMessage do
  alias Jack.Ripper.Parser.Messages.DriveScanMessage
  alias Jack.Ripper.State
  alias Jack.Ripper.State.Disc
  alias Jack.Ripper.State.Drive
  alias Jack.Ripper.State.Progress
  alias Jack.Ripper.State.SystemScan

  def apply(%DriveScanMessage{} = message, state) do
    drive = %Drive{
      index: message.index,
      status: message.status,
      device_name: message.device_name,
      drive_name: message.drive_name,
      disc:
        if(message.disc_type,
          do: %Disc{disc_type: message.disc_type, name: disc_name},
          else: nil
        )
    }

    get_and_update_in(state, [:system, :drives], &{&1, [drive | &1]})
  end
end
