defmodule Jack.Ripper.ProcessRunner do
  @moduledoc false

  @type streaming_result :: Jack.Ripper.ProcessAPI.streaming_result()

  @callback stream((port() -> any()), [String.t()]) :: Enumerable.t(streaming_result())

  defp implementation do
    Application.get_env(:jack, :ripper_process_runner, Jack.Ripper.Process)
  end

  def stream(on_port_open, args) when is_function(on_port_open, 1) do
    implementation().stream(on_port_open, args)
  end
end
