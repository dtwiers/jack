defmodule Jack.Ripper.Coordinator do
  @moduledoc false

  alias Jack.MasterStatus
  alias Jack.Ripper.Parser
  alias Jack.Ripper.Parser.Messages.DriveScanMessage
  alias Jack.Ripper.ProcessAPI
  require Logger

  @scan_prelude ~w(-r --message=-stdout --progress=-stdout)
  @noscan_prelude @scan_prelude ++ ["--noscan"]

  def scan(drive_index) do
    args = @scan_prelude ++ ["info", "disc:#{drive_index}"]
    Logger.info("Starting full scan on drive #{drive_index}")

    Task.Supervisor.async(Jack.DriveTaskSupervisor, fn ->
      ProcessAPI.stream(args)
      |> Stream.map(&Parser.parse_line/1)
      |> Stream.reject(&is_nil/1)
      |> Stream.each(
        &MasterStatus.ripper_log_message(&1, drive_index: drive_index, operation: :scan)
      )
      |> Stream.run()
    end)
  end

  def info(drive_index) do
    args = @noscan_prelude ++ ["info", "disc:#{drive_index}"]
    Logger.info("Starting info scan on drive #{drive_index}")

    Task.Supervisor.async(Jack.DriveTaskSupervisor, fn ->
      ProcessAPI.stream(args)
      |> Stream.map(&Parser.parse_line/1)
      |> Stream.reject(&is_nil/1)
      |> Stream.reject(&is_drive_scan?/1)
      |> Stream.each(
        &MasterStatus.ripper_log_message(&1, drive_index: drive_index, operation: :info)
      )
      |> Stream.run()
    end)
  end

  def rip(drive_index) do
    rip(drive_index, 0, "/tmp/jack_rip")
  end

  def rip(drive_index, title_index, output_dir) do
    args = @noscan_prelude ++ ["mkv", "disc:#{drive_index}", "#{title_index}", "#{output_dir}"]
    Logger.info("Starting rip on drive #{drive_index}, title #{title_index} to #{output_dir}")

    Task.Supervisor.async(Jack.DriveTaskSupervisor, fn ->
      ProcessAPI.stream(args)
      |> Stream.map(&Parser.parse_line/1)
      |> Stream.reject(&is_nil/1)
      |> Stream.reject(&is_drive_scan?/1)
      |> Stream.each(
        &MasterStatus.ripper_log_message(&1, drive_index: drive_index, operation: :rip)
      )
      |> Stream.run()
    end)
  end

  defp is_drive_scan?(%DriveScanMessage{}), do: true
  defp is_drive_scan?(_), do: false
end
