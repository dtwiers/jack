defmodule Jack.Ripper.ProcessAPI do
  @moduledoc false

  @type streaming_result ::
          {:line, String.t()}
          | {:exit, non_neg_integer()}
          | {:timeout_exceeded, non_neg_integer()}
          | {:cancelled, term()}

  @callback stream(args :: [String.t()]) :: Enumerable.t(streaming_result())

  @callback kill(port()) :: :ok

  defp implementation do
    Application.get_env(:jack, :ripper_process, Jack.Ripper.Process)
  end

  def stream(args) do
    implementation().stream(args)
  end

  def kill(port) do
    implementation().kill(port)
  end
end
