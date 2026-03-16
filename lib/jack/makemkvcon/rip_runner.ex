defmodule Jack.Makemkvcon.RipRunner do
  @moduledoc """
  Runs makemkvcon rip operations.
  """

  def rip(drive_index, title_indices, output_path) do
    File.mkdir_p!(output_path)

    title_indices
    |> Task.async_stream(
      fn title_index ->
        rip_title(drive_index, title_index, output_path)
      end,
      timeout: :infinity,
      max_concurrency: 1
    )
    |> Enum.to_list()
  end

  defp rip_title(drive_index, title_index, output_path) do
    args = [
      "-r",
      "mkv",
      "dev:/dev/sr#{drive_index}",
      Integer.to_string(title_index),
      output_path
    ]

    {output, exit_code} = System.cmd("makemkvcon", args, stderr_to_stdout: true)

    {title_index, exit_code, output}
  end
end
