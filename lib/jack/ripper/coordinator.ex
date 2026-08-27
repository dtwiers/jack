defmodule Jack.Ripper.Coordinator do
  @moduledoc false

  alias Jack.MasterStatus
  alias Jack.Ripper.Operation
  alias Jack.Ripper.Parser
  alias Jack.Ripper.Parser.Messages.DriveScanMessage
  alias Jack.Ripper.ProcessRunner
  require Logger

  @scan_prelude ~w(-r --messages=-stdout --progress=-stdout)
  @noscan_prelude @scan_prelude ++ ["--noscan"]

  def scan do
    args = @scan_prelude ++ ["info", "disc:9999"]
    Logger.info("Starting full scan on drive 9999")

    start_operation(:scan, 9999, args)
  end

  def info(drive_index) do
    args = @noscan_prelude ++ ["info", "disc:#{drive_index}"]
    Logger.info("Starting info scan on drive #{drive_index}")

    start_operation(:info, drive_index, args)
  end

  def rip(drive_index, title_index, output_dir) do
    args = @noscan_prelude ++ ["mkv", "disc:#{drive_index}", "#{title_index}", "#{output_dir}"]
    Logger.info("Starting rip on drive #{drive_index}, title #{title_index} to #{output_dir}")

    start_operation(:rip, drive_index, args)
  end

  defp start_operation(kind, drive_index, args) do
    operation_id = make_ref()

    Task.Supervisor.async(Jack.DriveTaskSupervisor, fn ->
      case MasterStatus.try_acquire_optical_lock(operation_id) do
        :ok ->
          register_operation_before_start(kind, drive_index, operation_id)

          try do
            kind
            |> stream_operation(drive_index, operation_id, args)
            |> Stream.run()

            complete_operation(kind, operation_id)
            :ok
          rescue
            error ->
              report_runner_failure(operation_id, error)
          catch
            :exit, reason ->
              report_launch_failure(operation_id, reason)

            kind, reason ->
              report_runner_failure(operation_id, {kind, reason})
          after
            MasterStatus.release_optical_lock(operation_id)
          end

        {:error, :busy} ->
          {:error, :optical_lock_unavailable}
      end
    end)
  end

  defp stream_operation(kind, drive_index, operation_id, args) do
    stream =
      ProcessRunner.stream(
        fn port ->
          MasterStatus.register_ripper_operation(operation(kind, drive_index, operation_id, port))
        end,
        args
      )
      |> Stream.map(&Parser.parse_line/1)
      |> Stream.reject(&is_nil/1)

    stream = if kind == :scan, do: stream, else: Stream.reject(stream, &drive_scan?/1)

    Stream.each(
      stream,
      &MasterStatus.ripper_log_message(&1,
        drive_index: drive_index,
        operation: kind,
        operation_id: operation_id
      )
    )
  end

  defp report_launch_failure(operation_id, reason) do
    Logger.error("Could not start makemkvcon: #{inspect(reason)}")
    MasterStatus.fail_ripper_operation(operation_id, reason)
    {:error, {:launch_failed, reason}}
  end

  defp report_runner_failure(operation_id, reason) do
    Logger.error("Ripper operation failed unexpectedly: #{inspect(reason)}")
    MasterStatus.fail_ripper_operation(operation_id, reason)
    {:error, {:runner_failed, reason}}
  end

  defp operation(kind, drive_index, operation_id, port \\ nil) do
    %Operation{
      id: operation_id,
      kind: kind,
      drive_index: drive_index,
      port: port,
      owner_pid: self()
    }
  end

  defp register_operation_before_start(kind, drive_index, operation_id) do
    MasterStatus.register_ripper_operation(operation(kind, drive_index, operation_id))
  end

  defp complete_operation(:scan, operation_id), do: MasterStatus.complete_scan(operation_id)

  defp complete_operation(_kind, operation_id),
    do: MasterStatus.complete_ripper_operation(operation_id)

  defp drive_scan?(%DriveScanMessage{}), do: true
  defp drive_scan?(_), do: false
end
