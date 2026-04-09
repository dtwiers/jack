defmodule Jack.Ripper.Coordinator do
  @moduledoc false

  alias Jack.MasterStatus
  alias Jack.Ripper.Operation
  alias Jack.Ripper.Parser
  alias Jack.Ripper.Parser.Messages.DriveScanMessage
  alias Jack.Ripper.ProcessRunner
  require Logger

  @scan_prelude ~w(-r --message=-stdout --progress=-stdout)
  @noscan_prelude @scan_prelude ++ ["--noscan"]

  def scan do
    args = @scan_prelude ++ ["info", "disc:9999"]
    Logger.info("Starting full scan on drive 9999")

    Task.Supervisor.async(Jack.DriveTaskSupervisor, fn ->
      ProcessRunner.stream(
        fn port ->
          MasterStatus.register_ripper_operation(%Operation{
            kind: :scan,
            drive_index: 9999,
            port: port,
            owner_pid: self()
          })
        end,
        args
      )
      |> Stream.map(&Parser.parse_line/1)
      |> Stream.reject(&is_nil/1)
      |> Stream.each(&MasterStatus.ripper_log_message(&1, drive_index: 9999, operation: :scan))
      |> Stream.run()

      case MasterStatus.get_state().ripper_state.system.status do
        :cancelled -> MasterStatus.complete_ripper_operation(:scan)
        _ -> MasterStatus.complete_scan()
      end
    end)
  end

  def info(drive_index) do
    args = @noscan_prelude ++ ["info", "disc:#{drive_index}"]
    Logger.info("Starting info scan on drive #{drive_index}")

    Task.Supervisor.async(Jack.DriveTaskSupervisor, fn ->
      ProcessRunner.stream(
        fn port ->
          MasterStatus.register_ripper_operation(%Operation{
            kind: :info,
            drive_index: drive_index,
            port: port,
            owner_pid: self()
          })
        end,
        args
      )
      |> Stream.map(&Parser.parse_line/1)
      |> Stream.reject(&is_nil/1)
      |> Stream.reject(&drive_scan?/1)
      |> Stream.each(
        &MasterStatus.ripper_log_message(&1, drive_index: drive_index, operation: :info)
      )
      |> Stream.run()

      MasterStatus.complete_ripper_operation(:info)
    end)
  end

  def rip(drive_index) do
    rip(drive_index, 0, "/tmp/jack_rip")
  end

  def rip(drive_index, title_index, output_dir) do
    args = @noscan_prelude ++ ["mkv", "disc:#{drive_index}", "#{title_index}", "#{output_dir}"]
    Logger.info("Starting rip on drive #{drive_index}, title #{title_index} to #{output_dir}")

    Task.Supervisor.async(Jack.DriveTaskSupervisor, fn ->
      ProcessRunner.stream(
        fn port ->
          MasterStatus.register_ripper_operation(%Operation{
            kind: :rip,
            drive_index: drive_index,
            port: port,
            owner_pid: self()
          })
        end,
        args
      )
      |> Stream.map(&Parser.parse_line/1)
      |> Stream.reject(&is_nil/1)
      |> Stream.reject(&drive_scan?/1)
      |> Stream.each(
        &MasterStatus.ripper_log_message(&1, drive_index: drive_index, operation: :rip)
      )
      |> Stream.run()

      MasterStatus.complete_ripper_operation(:rip)
    end)
  end

  defp drive_scan?(%DriveScanMessage{}), do: true
  defp drive_scan?(_), do: false
end
