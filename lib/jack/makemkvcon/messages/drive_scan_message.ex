defmodule Jack.Makemkvcon.Messages.DriveScanMessage do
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
