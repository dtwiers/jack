defmodule Jack.TestSupport.RipDiscValidator do
  @moduledoc false

  @behaviour Jack.Ripper.DiscValidator

  @impl true
  def validate(drive_index, _expected_fingerprint, _opts), do: {:ok, drive_index}
end
