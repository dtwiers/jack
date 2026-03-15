defmodule Jack.Makemkvcon do
  alias Jack.Makemkvcon.Output
  @binary_name "makemkvcon"
  @drive_number 0

  def scan_drive(drive_number \\ @drive_number) do
    {output, _exit_code} =
      System.cmd(@binary_name, ~w(--debug -r info) ++ ["disc:#{drive_number}"])

    Output.parse_output_log(output)
  end
end
