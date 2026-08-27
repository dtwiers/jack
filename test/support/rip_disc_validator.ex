defmodule Jack.TestSupport.RipDiscValidator do
  @moduledoc false

  @behaviour Jack.Ripper.DiscValidator

  @impl true
  def validate(_drive_index, _expected_fingerprint, _opts), do: :ok
end
