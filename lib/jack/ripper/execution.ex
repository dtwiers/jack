defmodule Jack.Ripper.Execution do
  @moduledoc false

  require Logger

  alias Jack.MasterStatus
  alias Jack.Media.{Rip, RipInspector, Ripping}
  alias Jack.Ripper.{DiscValidator, Operation, Parser, ProcessRunner, Staging, State}

  @rip_prelude ~w(-r --messages=-stdout --progress=-stdout --noscan)

  def perform(job) do
    case Ripping.claim(rip_id(job), job.id) do
      {:ok, %Rip{} = rip} ->
        execute(rip, job)

      {:error, :not_eligible} ->
        :ok

      {:error, :not_found} ->
        :ok

      {:error, reason} ->
        {:error, reason}

      other ->
        raise WithClauseError, term: other
    end
  end

  defp execute(rip, job) do
    operation_id = {:rip, rip.id, job.id}

    case MasterStatus.try_acquire_optical_lock(operation_id) do
      :ok ->
        try do
          validate_then_rip(rip, operation_id)
        after
          MasterStatus.release_optical_lock(operation_id)
        end

      {:error, :busy} ->
        Ripping.defer_validation(rip.id)
        {:snooze, rip_config(:optical_retry_seconds, 5)}
    end
  end

  defp validate_then_rip(rip, operation_id) do
    case DiscValidator.validate(rip.drive_index, rip.disc_fingerprint) do
      :ok ->
        run_attempt(rip, operation_id)

      {:error, reason} when reason in [:disc_missing, :disc_mismatch] ->
        wait_for_disc(rip, reason)

      {:error, reason} ->
        fail_without_retry(rip, reason)
    end
  end

  defp wait_for_disc(rip, reason) do
    {:ok, waiting_rip} = Ripping.begin_waiting_for_disc(rip.id, reason)

    if waiting_expired?(waiting_rip) do
      {:ok, _failed} = Ripping.fail(rip.id, "Expected disc was unavailable for 24 hours")
      :ok
    else
      {:snooze, div(rip_config(:disc_recheck_ms, :timer.minutes(5)), 1000)}
    end
  end

  defp run_attempt(rip, operation_id) do
    with {:ok, attempt_number} <- Ripping.next_attempt_number(rip.id),
         {:ok, output_directory} <- Staging.prepare_attempt(rip.id, attempt_number) do
      run_makemkv(rip, operation_id, output_directory)
    else
      {:error, reason} -> fail_without_retry(rip, reason)
    end
  end

  defp run_makemkv(rip, operation_id, output_directory) do
    Process.delete({__MODULE__, :attempt})

    result =
      try do
        ProcessRunner.stream(
          fn port ->
            case Ripping.begin_attempt(rip.id, output_directory) do
              {:ok, attempt} ->
                Process.put({__MODULE__, :attempt}, attempt)

                MasterStatus.register_ripper_operation(%Operation{
                  id: operation_id,
                  kind: :rip,
                  drive_index: rip.drive_index,
                  port: port,
                  owner_pid: self(),
                  rip_id: rip.id,
                  attempt_number: attempt.attempt_number
                })

                Ripping.start_attempt(rip.id, attempt.id)

              {:error, reason} ->
                throw({:attempt_not_started, reason})
            end
          end,
          @rip_prelude ++
            ["mkv", "disc:#{rip.drive_index}", "#{rip.title_index}", output_directory]
        )
        |> Enum.reduce(%{exit_code: nil, timed_out?: false}, fn record, result ->
          process_record(rip, operation_id, record)

          case record do
            {:exit, code} -> %{result | exit_code: code}
            {:timeout_exceeded, _timeout} -> %{result | timed_out?: true}
            _ -> result
          end
        end)
      rescue
        error ->
          Logger.error(Exception.format(:error, error, __STACKTRACE__))
          {:launch_failed, Exception.message(error)}
      catch
        :throw, {:attempt_not_started, reason} -> {:attempt_not_started, reason}
      after
        MasterStatus.complete_ripper_operation(operation_id)
      end

    finish_runner_result(rip, output_directory, Process.get({__MODULE__, :attempt}), result)
  end

  defp finish_runner_result(rip, output_directory, nil, _result) do
    Staging.remove_empty_attempt(output_directory)
    fail_without_retry(rip, :launch_failed)
  end

  defp finish_runner_result(rip, output_directory, attempt, result) do
    if Ripping.cancellation_requested?(rip.id) do
      {:ok, _attempt} = Ripping.finish_attempt(rip.id, attempt.id, :cancelled)
      {:ok, _rip} = Ripping.cancel(rip.id)
      :ok
    else
      classify_runner_result(rip, output_directory, attempt, result)
    end
  end

  defp classify_runner_result(rip, output_directory, attempt, %{exit_code: 0, timed_out?: false}) do
    finalize_success(rip, attempt, output_directory)
  end

  defp classify_runner_result(rip, _output_directory, attempt, %{timed_out?: true}) do
    retry_or_fail(rip, attempt, :timeout, nil)
  end

  defp classify_runner_result(rip, _output_directory, attempt, %{exit_code: exit_code}) do
    retry_or_fail(rip, attempt, {:exit, exit_code}, exit_code)
  end

  defp classify_runner_result(rip, _output_directory, attempt, _result) do
    retry_or_fail(rip, attempt, :unexpected_runner_termination, nil)
  end

  defp process_record(rip, operation_id, record) do
    Logger.debug("MakeMKV rip #{rip.id}: #{inspect(record)}")

    case Parser.parse_line(record) do
      nil ->
        :ok

      message ->
        MasterStatus.ripper_log_message(message,
          drive_index: rip.drive_index,
          operation: :rip,
          operation_id: operation_id
        )

        persist_progress(rip.id, rip.drive_index)
    end
  end

  defp persist_progress(rip_id, drive_index) do
    progress =
      case State.get_drive_by_index(MasterStatus.get_state().ripper_state, drive_index) do
        %{operation: %{progress: progress}} -> progress
        _ -> %{}
      end

    Ripping.record_progress(rip_id, %{
      current_progress_percent:
        percentage(Map.get(progress, :current_progress), Map.get(progress, :max)),
      overall_progress_percent:
        percentage(Map.get(progress, :total_progress), Map.get(progress, :max)),
      current_task: Map.get(progress, :current_task),
      overall_task: Map.get(progress, :overall_task)
    })
  end

  defp finalize_success(rip, attempt, output_directory) do
    with :ok <- Staging.validate_attempt_directory(rip.id, output_directory),
         {:ok, metadata} <- RipInspector.inspect_output(output_directory),
         {:ok, _attempt} <-
           Ripping.finish_attempt(rip.id, attempt.id, :completed, nil,
             exit_code: 0,
             validation_result: :valid
           ),
         {:ok, _rip} <- Ripping.complete(rip.id, metadata) do
      :ok
    else
      {:error, reason} -> retry_or_fail(rip, attempt, reason, 0)
    end
  end

  defp retry_or_fail(rip, attempt, reason, exit_code) do
    Logger.warning("Rip #{rip.id} attempt #{attempt.attempt_number} failed: #{inspect(reason)}")
    error = concise_error(reason)

    {:ok, _attempt} =
      Ripping.finish_attempt(rip.id, attempt.id, :failed, error,
        exit_code: exit_code,
        validation_result: validation_result(reason)
      )

    if retry_available?(rip, attempt) do
      {:ok, _rip} = Ripping.retry_automatically(rip.id, error)
      {:snooze, div(rip_config(:automatic_retry_ms, :timer.seconds(30)), 1000)}
    else
      {:ok, _rip} = Ripping.fail(rip.id, error)
      :ok
    end
  end

  defp fail_without_retry(rip, reason) do
    {:ok, _failed} = Ripping.fail(rip.id, concise_error(reason))
    :ok
  end

  defp retry_available?(rip, attempt) do
    attempt.cycle_number == rip.cycle_number and
      Ripping.attempts_in_cycle(rip.id, rip.cycle_number) < 2
  end

  defp waiting_expired?(rip) do
    DateTime.diff(DateTime.utc_now(:second), rip.waiting_for_disc_since, :second) >=
      div(rip_config(:waiting_expiry_ms, :timer.hours(24)), 1000)
  end

  defp percentage(value, max) when is_number(value) and is_number(max) and max > 0 do
    (value / max * 100) |> round() |> min(100) |> max(0)
  end

  defp percentage(_value, _max), do: nil

  defp validation_result(:timeout), do: :pending
  defp validation_result({:exit, _}), do: :pending
  defp validation_result(_), do: :unprobeable

  defp concise_error(:launch_failed), do: "MakeMKV could not start"
  defp concise_error(:timeout), do: "MakeMKV timed out"

  defp concise_error({:validation_failed, exit_code}),
    do: "MakeMKV disc validation exited with status #{exit_code}"

  defp concise_error(:validation_incomplete), do: "MakeMKV disc validation did not complete"
  defp concise_error({:exit, code}), do: "MakeMKV exited with status #{code}"
  defp concise_error(:file_not_found), do: "No MKV output was produced"
  defp concise_error(:ffprobe_incomplete_metadata), do: "ffprobe could not inspect the output"
  defp concise_error(reason), do: "Rip failed: #{inspect(reason)}"

  defp rip_config(key, default) do
    Application.get_env(:jack, :rip, []) |> Keyword.get(key, default)
  end

  defp rip_id(%{args: %{"rip_id" => rip_id}}), do: rip_id
  defp rip_id(%{args: %{rip_id: rip_id}}), do: rip_id
end
