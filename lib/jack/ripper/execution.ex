defmodule Jack.Ripper.Execution do
  @moduledoc false

  require Logger

  alias Jack.MasterStatus
  alias Jack.Media.{Rip, RipInspector, Ripping}
  alias Jack.Ripper.{DiscValidator, Operation, Parser, ProcessRunner, Staging, State}

  @rip_prelude ~w(-r --messages=-stdout --progress=-stdout --noscan)
  @progress_attempt_default_ms 2_000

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

    result =
      case MasterStatus.try_acquire_optical_lock(operation_id) do
        :ok ->
          try do
            validate_then_rip(rip, operation_id)
          rescue
            error ->
              handle_execution_exception(rip, operation_id, error)
          catch
            kind, reason ->
              handle_execution_exception(rip, operation_id, {kind, reason})
          after
            MasterStatus.release_optical_lock(operation_id)
          end

        {:error, :busy} ->
          Ripping.defer_validation(rip.id)
          {:snooze, rip_config(:optical_retry_seconds, 5)}
      end

    case result do
      {:retry_after_ms, delay_ms} ->
        Process.sleep(delay_ms)

        case Ripping.claim(rip.id, job.id) do
          {:ok, retry_rip} -> execute(retry_rip, job)
          {:error, reason} when reason in [:not_eligible, :not_found] -> :ok
          {:error, reason} -> {:error, reason}
        end

      result ->
        result
    end
  end

  defp validate_then_rip(rip, operation_id) do
    case recover_existing_output(rip) do
      {:ok, metadata, attempt} ->
        case Ripping.complete_attempt_and_rip(rip.id, attempt.id, metadata) do
          {:ok, _rip} -> apply_completed_desired_filename(rip.id)
          {:error, :cancellation_requested} -> cancel_attempt(rip.id, attempt.id)
          {:error, _reason} -> validate_disc_then_rip(rip, operation_id)
        end

      :error ->
        if rip.skip_disc_validation do
          run_attempt(rip, operation_id, rip.drive_index)
        else
          validate_disc_then_rip(rip, operation_id)
        end
    end
  end

  defp validate_disc_then_rip(rip, operation_id) do
    result = DiscValidator.validate(rip.drive_index, rip.disc_fingerprint, rip_id: rip.id)

    if Ripping.cancellation_requested?(rip.id) do
      cancel_rip(rip.id)
    else
      validate_result(rip, operation_id, result)
    end
  end

  defp recover_existing_output(rip) do
    case Ripping.current_attempt(rip.id) do
      %{cycle_number: cycle, status: status, output_directory: directory} = attempt
      when cycle == rip.cycle_number and status in [:failed, :interrupted] ->
        with :ok <- Staging.validate_attempt_directory(rip.id, directory),
             {:ok, metadata} <- RipInspector.inspect_output(directory) do
          {:ok, metadata, attempt}
        else
          _ -> :error
        end

      _ ->
        :error
    end
  end

  defp validate_result(rip, operation_id, {:ok, actual_drive_index}) do
    run_attempt(rip, operation_id, actual_drive_index)
  end

  defp validate_result(rip, _operation_id, {:error, reason})
       when reason in [:disc_missing, :disc_mismatch] do
    wait_for_disc(rip, reason)
  end

  defp validate_result(rip, _operation_id, {:error, reason}) do
    fail_without_retry(rip, reason)
  end

  defp validate_result(rip, _operation_id, _result) do
    fail_without_retry(rip, :validation_incomplete)
  end

  defp wait_for_disc(rip, reason) do
    case Ripping.begin_waiting_for_disc(rip.id, reason) do
      :ok ->
        :ok

      {:ok, waiting_rip} ->
        if waiting_expired?(waiting_rip) do
          fail_without_retry(waiting_rip, "Expected disc was unavailable for 24 hours")
        else
          {:snooze, div(rip_config(:disc_recheck_ms, :timer.minutes(5)), 1000)}
        end

      {:error, :not_eligible} ->
        if Ripping.cancellation_requested?(rip.id), do: cancel_rip(rip.id), else: :ok
    end
  end

  defp run_attempt(rip, operation_id, actual_drive_index) do
    case Ripping.next_attempt_number(rip.id) do
      {:ok, attempt_number} ->
        prepare_attempt(rip, operation_id, actual_drive_index, attempt_number)

      {:error, reason} ->
        fail_without_retry(rip, reason)
    end
  end

  defp prepare_attempt(rip, operation_id, actual_drive_index, attempt_number) do
    case Staging.prepare_attempt(rip.id, attempt_number) do
      {:ok, output_directory} ->
        case Ripping.begin_attempt(rip.id, output_directory) do
          {:ok, attempt} -> run_makemkv(rip, operation_id, attempt, actual_drive_index)
          {:error, reason} -> fail_without_retry(rip, reason)
        end

      {:error, reason} ->
        fail_without_retry(rip, {:staging_error, reason})
    end
  end

  defp run_makemkv(rip, operation_id, attempt, actual_drive_index) do
    Process.delete({__MODULE__, :last_progress_attrs})
    Process.delete({__MODULE__, :last_progress_attempted_at})

    result =
      try do
        ProcessRunner.stream(
          &register_and_start_attempt(rip, operation_id, attempt, actual_drive_index, &1),
          @rip_prelude ++
            ["mkv", "disc:#{actual_drive_index}", "#{rip.title_index}", attempt.output_directory]
        )
        |> Enum.reduce(%{exit_code: nil, timed_out?: false, cancelled?: false}, fn record,
                                                                                   result ->
          process_record(rip, operation_id, actual_drive_index, record)

          case record do
            {:exit, code} -> %{result | exit_code: code}
            {:timeout_exceeded, _timeout} -> %{result | timed_out?: true}
            {:cancelled, _reason} -> %{result | cancelled?: true}
            _ -> result
          end
        end)
      rescue
        error in ErlangError ->
          Logger.error(Exception.format(:error, error, __STACKTRACE__))
          {:launch_failed, error.original}

        error ->
          Logger.error(Exception.format(:error, error, __STACKTRACE__))
          {:runner_exception, Exception.message(error)}
      catch
        :throw, {:attempt_not_started, reason} -> {:attempt_not_started, reason}
      after
        MasterStatus.complete_ripper_operation(operation_id)
      end

    finish_runner_result(rip, attempt, result)
  end

  defp register_and_start_attempt(rip, operation_id, attempt, actual_drive_index, port) do
    if Ripping.cancellation_requested?(rip.id) do
      throw({:attempt_not_started, :cancellation_requested})
    end

    MasterStatus.register_ripper_operation(%Operation{
      id: operation_id,
      kind: :rip,
      drive_index: actual_drive_index,
      port: port,
      owner_pid: self(),
      rip_id: rip.id,
      attempt_number: attempt.attempt_number
    })

    if Ripping.cancellation_requested?(rip.id) do
      throw({:attempt_not_started, :cancellation_requested})
    end

    case Ripping.start_attempt(rip.id, attempt.id) do
      {:ok, _started_attempt} -> :ok
      {:error, reason} -> throw({:attempt_not_started, reason})
    end
  end

  defp finish_runner_result(rip, attempt, result) do
    if Ripping.cancellation_requested?(rip.id) do
      cancel_attempt(rip.id, attempt.id)
    else
      classify_runner_result(rip, attempt, result)
    end
  end

  defp classify_runner_result(rip, attempt, %{exit_code: 0, timed_out?: false}) do
    finalize_success(rip, attempt, attempt.output_directory)
  end

  defp classify_runner_result(rip, attempt, %{timed_out?: true}) do
    retry_or_fail(rip, attempt, :timeout, nil)
  end

  defp classify_runner_result(rip, attempt, %{cancelled?: true}) do
    cancel_attempt(rip.id, attempt.id)
  end

  defp classify_runner_result(rip, attempt, %{exit_code: nil, timed_out?: false}) do
    retry_or_fail(rip, attempt, :unexpected_runner_termination, nil)
  end

  defp classify_runner_result(rip, attempt, %{exit_code: exit_code}) do
    retry_or_fail(rip, attempt, {:exit, exit_code}, exit_code)
  end

  defp classify_runner_result(rip, attempt, {:launch_failed, reason}) do
    fail_attempt_without_retry(rip, attempt, {:launch_failed, reason})
  end

  defp classify_runner_result(rip, attempt, {:runner_exception, reason}) do
    if reason in [:enoent, "enoent"] do
      fail_attempt_without_retry(rip, attempt, {:launch_failed, reason})
    else
      retry_or_fail(rip, attempt, :unexpected_runner_termination, nil)
    end
  end

  defp classify_runner_result(rip, attempt, {:attempt_not_started, reason}) do
    fail_attempt_without_retry(rip, attempt, reason)
  end

  defp classify_runner_result(rip, attempt, _result) do
    retry_or_fail(rip, attempt, :unexpected_runner_termination, nil)
  end

  defp process_record(rip, operation_id, actual_drive_index, record) do
    Logger.debug("MakeMKV rip #{rip.id}: #{inspect(record)}")

    case Parser.parse_line(record) do
      nil ->
        :ok

      message ->
        MasterStatus.ripper_log_message(message,
          drive_index: actual_drive_index,
          operation: :rip,
          operation_id: operation_id
        )

        persist_progress(rip.id, actual_drive_index)
    end
  end

  defp persist_progress(rip_id, drive_index) do
    progress =
      case State.get_drive_by_index(MasterStatus.get_state().ripper_state, drive_index) do
        %{operation: %{progress: progress}} -> progress
        _ -> %{}
      end

    attrs = %{
      current_progress_percent:
        percentage(Map.get(progress, :current_progress), Map.get(progress, :max)),
      overall_progress_percent:
        percentage(Map.get(progress, :total_progress), Map.get(progress, :max)),
      current_task: Map.get(progress, :current_task),
      overall_task: Map.get(progress, :overall_task)
    }

    if progress_persistence_due?(attrs) do
      note_progress_attempt(attrs)
      Ripping.record_progress(rip_id, attrs)
    else
      :ok
    end
  end

  # MakeMKV emits progress many times per second. The database write itself is
  # throttled inside Ripping, but even a no-op persistence attempt opens a
  # locked transaction, so unchanged or too-recent values are skipped here.
  defp progress_persistence_due?(attrs) do
    last = Process.get({__MODULE__, :last_progress_attrs})

    cond do
      is_nil(last) ->
        true

      attrs == last ->
        false

      {attrs.current_task, attrs.overall_task} != {last.current_task, last.overall_task} ->
        true

      progress_attempt_interval_elapsed?() ->
        true

      true ->
        false
    end
  end

  defp progress_attempt_interval_elapsed? do
    case Process.get({__MODULE__, :last_progress_attempted_at}) do
      nil ->
        true

      attempted_at ->
        System.monotonic_time(:millisecond) - attempted_at >= progress_persist_interval_ms()
    end
  end

  defp note_progress_attempt(attrs) do
    Process.put({__MODULE__, :last_progress_attrs}, attrs)
    Process.put({__MODULE__, :last_progress_attempted_at}, System.monotonic_time(:millisecond))
  end

  defp progress_persist_interval_ms do
    rip_config(:progress_persist_interval_ms, @progress_attempt_default_ms)
  end

  defp finalize_success(rip, attempt, output_directory) do
    with {:ok, _attempt} <- Ripping.validate_attempt_output(rip.id, attempt.id),
         :ok <- Staging.validate_attempt_directory(rip.id, output_directory),
         :ok <- rename_output_with_desired_filename(rip.id, output_directory),
         {:ok, metadata} <- RipInspector.inspect_output(output_directory),
         {:ok, _rip} <- Ripping.complete_attempt_and_rip(rip.id, attempt.id, metadata) do
      apply_completed_desired_filename(rip.id)
    else
      {:error, :cancellation_requested} -> cancel_attempt(rip.id, attempt.id)
      {:error, reason} -> retry_or_fail(rip, attempt, reason, 0, retryable_output_error?(reason))
    end
  end

  defp apply_completed_desired_filename(rip_id) do
    case Ripping.apply_desired_filename(rip_id) do
      {:ok, _rip} ->
        :ok

      {:error, reason} ->
        Logger.error(
          "Rip #{rip_id} completed, but the desired filename could not be applied: #{inspect(reason)}"
        )

        :ok
    end
  end

  defp rename_output_with_desired_filename(rip_id, output_directory) do
    case Jack.Media.get_rip_by_id(rip_id) do
      %Rip{desired_filename: desired_filename} when is_binary(desired_filename) ->
        with {:ok, source_path} <- RipInspector.find_playable_file(output_directory),
             {:ok, _destination} <-
               Staging.rename_output_file(
                 rip_id,
                 output_directory,
                 source_path,
                 desired_filename
               ) do
          :ok
        end

      %Rip{} ->
        :ok

      nil ->
        {:error, :not_found}
    end
  end

  defp retry_or_fail(rip, attempt, reason, exit_code, retryable? \\ true) do
    Logger.warning("Rip #{rip.id} attempt #{attempt.attempt_number} failed: #{inspect(reason)}")
    error = concise_error(reason)

    case Ripping.finish_attempt(rip.id, attempt.id, :failed, error,
           exit_code: exit_code,
           validation_result: validation_result(reason)
         ) do
      {:ok, _attempt} -> :ok
      {:error, :attempt_terminal} -> :ok
      {:error, _reason} -> :ok
    end

    retry_or_fail_after_finish(rip, attempt, error, retryable?)
  end

  defp retry_or_fail_after_finish(rip, attempt, error, retryable?) do
    cond do
      Ripping.cancellation_requested?(rip.id) ->
        cancel_rip(rip.id)

      retryable? and retry_available?(rip, attempt) ->
        case Ripping.retry_automatically(rip.id, error) do
          {:ok, _rip} -> {:retry_after_ms, rip_config(:automatic_retry_ms, :timer.seconds(30))}
          {:error, :cancellation_requested} -> cancel_rip(rip.id)
          {:error, _reason} -> :ok
        end

      true ->
        fail_without_retry(rip, error)
    end
  end

  defp fail_attempt_without_retry(rip, attempt, reason) do
    case Ripping.finish_attempt(rip.id, attempt.id, :failed, concise_error(reason)) do
      {:ok, _attempt} -> fail_without_retry(rip, reason)
      {:error, :attempt_terminal} -> fail_without_retry(rip, reason)
      {:error, _reason} -> fail_without_retry(rip, reason)
    end
  end

  defp handle_execution_exception(rip, operation_id, error) do
    Logger.error("Rip #{rip.id} execution failed unexpectedly: #{inspect(error)}")
    MasterStatus.complete_ripper_operation(operation_id)

    if Ripping.cancellation_requested?(rip.id) do
      case Ripping.current_attempt(rip.id) do
        %{status: status, id: attempt_id}
        when status in [:preparing, :ripping, :validating_output] ->
          cancel_attempt(rip.id, attempt_id)

        _ ->
          cancel_rip(rip.id)
      end
    else
      case Ripping.current_attempt(rip.id) do
        %{status: status} = attempt when status in [:preparing, :ripping, :validating_output] ->
          retry_or_fail(rip, attempt, :unexpected_runner_termination, nil)

        _ ->
          fail_without_retry(rip, :unexpected_runner_termination)
      end
    end
  end

  defp fail_without_retry(rip, reason) do
    case Ripping.fail(rip.id, concise_error(reason)) do
      {:ok, _failed} -> :ok
      {:error, :cancellation_requested} -> cancel_rip(rip.id)
      {:error, _reason} -> :ok
    end
  end

  defp cancel_attempt(rip_id, attempt_id) do
    case Ripping.finish_attempt(rip_id, attempt_id, :cancelled, "Rip cancelled",
           validation_result: :pending
         ) do
      {:ok, _attempt} -> :ok
      {:error, :attempt_terminal} -> :ok
      {:error, _reason} -> :ok
    end

    case Ripping.cancel(rip_id) do
      {:ok, _rip} -> :ok
      {:error, _reason} -> :ok
    end
  end

  defp cancel_rip(rip_id) do
    case Ripping.cancel(rip_id) do
      {:ok, _rip} -> :ok
      {:error, _reason} -> :ok
    end
  end

  defp retryable_output_error?(reason) do
    reason not in [
      :invalid_staging_root,
      :path_escapes_staging_root,
      :symlink_not_allowed,
      :enoent,
      :eacces,
      :enospc,
      :invalid_ffprobe_configuration,
      {:ffprobe_failed, :enoent},
      {:ffprobe_failed, {:launch_failed, :enoent}}
    ]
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
  defp validation_result(:file_not_found), do: :missing
  defp validation_result(:empty_file), do: :empty
  defp validation_result(:multiple_mkv_files), do: :multiple
  defp validation_result(_), do: :unprobeable

  defp concise_error(:launch_failed), do: "MakeMKV could not start"
  defp concise_error(message) when is_binary(message), do: message
  defp concise_error({:launch_failed, _reason}), do: "MakeMKV could not start"
  defp concise_error({:runner_exception, _reason}), do: "MakeMKV stopped unexpectedly"
  defp concise_error(:unexpected_runner_termination), do: "MakeMKV stopped unexpectedly"

  defp concise_error({:staging_error, :invalid_staging_root}),
    do: "Rip staging root is invalid or unavailable"

  defp concise_error({:staging_error, :enoent}),
    do: "Rip staging root does not exist"

  defp concise_error({:staging_error, :eacces}),
    do: "Rip staging root is not writable"

  defp concise_error({:staging_error, :enospc}),
    do: "Rip staging storage is full"

  defp concise_error({:staging_error, :attempt_directory_exists}),
    do: "Rip staging attempt directory already contains data"

  defp concise_error(:timeout), do: "MakeMKV timed out"

  defp concise_error({:validation_failed, exit_code}),
    do: "MakeMKV disc validation exited with status #{exit_code}"

  defp concise_error(:validation_incomplete), do: "MakeMKV disc validation did not complete"
  defp concise_error({:exit, code}), do: "MakeMKV exited with status #{code}"
  defp concise_error(:file_not_found), do: "No MKV output was produced"
  defp concise_error(:empty_file), do: "The MKV output was empty"
  defp concise_error(:multiple_mkv_files), do: "Multiple MKV outputs were produced"
  defp concise_error(:ffprobe_incomplete_metadata), do: "ffprobe could not inspect the output"
  defp concise_error(:invalid_ffprobe_configuration), do: "ffprobe configuration is invalid"
  defp concise_error({:ffprobe_failed, :enoent}), do: "ffprobe executable was not found"

  defp concise_error({:ffprobe_failed, {:launch_failed, :enoent}}),
    do: "ffprobe executable was not found"

  defp concise_error(reason), do: "Rip failed: #{inspect(reason)}"

  defp rip_config(key, default) do
    Application.get_env(:jack, :rip, []) |> Keyword.get(key, default)
  end

  defp rip_id(%{args: %{"rip_id" => rip_id}}), do: rip_id
  defp rip_id(%{args: %{rip_id: rip_id}}), do: rip_id
end
