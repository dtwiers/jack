defmodule Jack.Makemkvcon.Executor.Default do
  @moduledoc """
  Default executor that calls makemkvcon directly.
  """

  @behaviour Jack.Makemkvcon.Executor

  @impl true
  def info(drive, _opts \\ []) do
    {output, _exit_code} = System.cmd("makemkvcon", ["-r", "info", "disc:#{drive}"])
    output
  end
end
