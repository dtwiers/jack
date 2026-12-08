defmodule Jack.Ripper.DiscValidator do
  @moduledoc false

  @callback validate(non_neg_integer(), String.t(), keyword()) ::
              {:ok, non_neg_integer()} | {:error, :disc_missing | :disc_mismatch | term()}

  def validate(drive_index, expected_fingerprint, opts \\ []) do
    implementation().validate(drive_index, expected_fingerprint, opts)
  end

  defp implementation do
    Application.get_env(:jack, :rip_disc_validator, Jack.Ripper.MakeMKVDiscValidator)
  end
end
