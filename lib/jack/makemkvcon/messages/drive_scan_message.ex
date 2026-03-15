defmodule Jack.Makemkvcon.Messages.DriveScanMessage do
  defstruct [:index, :status, :flags, :disc_type, :device_name, :drive_name, :disc_name]

  def maybe_new(["DRV:" <> index, status, _enabled, flags, device_name, drive_name, disc_name]) do
    drive_status =
      case String.to_integer(status) do
        0 -> :empty
        1 -> :open
        2 -> :closed
        3 -> :loading
        _ -> :not_attached
      end

    disc_type =
      case String.to_integer(flags) do
        0 -> :cd
        1 -> :dvd
        12 -> :blu_ray
        28 -> :blu_ray
      end

    %__MODULE__{
      index: index |> String.to_integer(),
      status: drive_status,
      flags: flags |> String.to_integer(),
      disc_type: disc_type,
      device_name: device_name,
      drive_name: drive_name,
      disc_name: disc_name
    }
  end

  def maybe_new(_value), do: nil
end
