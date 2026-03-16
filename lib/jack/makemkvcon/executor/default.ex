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

  @impl true
  def rip(drive, titles, output_path, _opts \\ []) do
    File.mkdir_p!(output_path)

    args =
      ["-r", "mkv", "dev:/dev/sr#{drive}"] ++
        Enum.map(titles, &Integer.to_string/1) ++
        [output_path]

    {output, exit_code} = System.cmd("makemkvcon", args, stderr_to_stdout: true)

    if exit_code == 0 do
      {:ok, output}
    else
      {:error, output}
    end
  end
end
