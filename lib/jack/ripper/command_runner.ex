defmodule Jack.Ripper.CommandRunner do
  @moduledoc false

  @callback run(String.t(), [String.t()], timeout: pos_integer()) ::
              {:ok, String.t(), non_neg_integer()} | {:error, term()}

  def run(executable, args, opts) do
    implementation().run(executable, args, opts)
  end

  defp implementation do
    Application.get_env(:jack, :ripper_command_runner, Jack.Ripper.SystemCommandRunner)
  end
end
