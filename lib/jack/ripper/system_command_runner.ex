defmodule Jack.Ripper.SystemCommandRunner do
  @moduledoc false

  @behaviour Jack.Ripper.CommandRunner

  @impl true
  def run(executable, args, opts) do
    timeout = Keyword.fetch!(opts, :timeout)

    task = Task.async(fn -> System.cmd(executable, args, stderr_to_stdout: true) end)

    case Task.yield(task, timeout) || Task.shutdown(task, :brutal_kill) do
      {:ok, {output, exit_code}} -> {:ok, output, exit_code}
      nil -> {:error, :timeout}
      {:exit, reason} -> {:error, {:launch_failed, reason}}
    end
  rescue
    error in ErlangError -> {:error, {:launch_failed, error.original}}
  end
end
