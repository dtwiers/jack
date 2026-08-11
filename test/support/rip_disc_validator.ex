defmodule Jack.TestSupport.RipDiscValidator do
  @behaviour Jack.Ripper.DiscValidator

  @impl true
  def validate(_drive_index, _expected_fingerprint), do: :ok
end
