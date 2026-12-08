defmodule Jack.Ripper.MakeMKVDiscValidator do
  @moduledoc false

  @behaviour Jack.Ripper.DiscValidator

  alias Jack.MasterStatus
  alias Jack.Media.RipFingerprint
  alias Jack.Ripper.{Operation, Parser, ProcessRunner, State}

  @prelude ~w(-r --messages=-stdout --progress=-stdout)

  @impl true
  def validate(preferred_drive_index, expected_fingerprint, opts \\ []) do
    drive_indexes = candidate_drive_indexes(preferred_drive_index)

    validate_candidates(drive_indexes, expected_fingerprint, opts, %{
      all_missing?: true,
      mismatch?: false,
      first_error: nil
    })
  end

  defp candidate_drive_indexes(preferred_drive_index) do
    drives = MasterStatus.get_state().ripper_state.system.drives || []

    drive_indexes = drives |> Enum.map(& &1.index) |> Enum.uniq() |> Enum.sort()

    if preferred_drive_index in drive_indexes do
      [preferred_drive_index | Enum.reject(drive_indexes, &(&1 == preferred_drive_index))]
    else
      drive_indexes
    end
  end

  defp validate_candidates([], _expected_fingerprint, _opts, %{all_missing?: true}),
    do: {:error, :disc_missing}

  defp validate_candidates([], _expected_fingerprint, _opts, %{mismatch?: true}),
    do: {:error, :disc_mismatch}

  defp validate_candidates([], _expected_fingerprint, _opts, %{first_error: reason}),
    do: {:error, reason}

  defp validate_candidates([drive_index | rest], expected_fingerprint, opts, outcomes) do
    case validate_drive(drive_index, expected_fingerprint, opts) do
      {:ok, ^drive_index} = match -> match
      result -> continue_validation(result, rest, expected_fingerprint, opts, outcomes)
    end
  end

  defp validate_drive(drive_index, expected_fingerprint, opts) do
    case scan_disc(drive_index, make_ref(), opts) do
      0 -> fingerprint_matches?(drive_index, expected_fingerprint)
      {:error, _reason} = error -> error
      exit_code when is_integer(exit_code) -> {:error, {:validation_failed, exit_code}}
      _ -> {:error, :validation_incomplete}
    end
  end

  defp continue_validation({:error, :disc_missing}, rest, expected_fingerprint, opts, outcomes) do
    validate_candidates(rest, expected_fingerprint, opts, outcomes)
  end

  defp continue_validation({:error, :disc_mismatch}, rest, expected_fingerprint, opts, outcomes) do
    validate_candidates(rest, expected_fingerprint, opts, %{
      outcomes
      | all_missing?: false,
        mismatch?: true
    })
  end

  defp continue_validation({:error, reason}, rest, expected_fingerprint, opts, outcomes) do
    validate_candidates(rest, expected_fingerprint, opts, %{
      outcomes
      | all_missing?: false,
        first_error: outcomes.first_error || reason
    })
  end

  defp scan_disc(drive_index, operation_id, opts) do
    ProcessRunner.stream(
      &register_operation(&1, drive_index, operation_id, opts[:rip_id]),
      @prelude ++ ["info", "disc:#{drive_index}"]
    )
    |> Enum.reduce(nil, &process_record(&1, &2, drive_index, operation_id))
  rescue
    error -> {:error, {:validation_launch_failed, Exception.message(error)}}
  after
    MasterStatus.complete_ripper_operation(operation_id)
  end

  defp register_operation(port, drive_index, operation_id, rip_id) do
    MasterStatus.register_ripper_operation(%Operation{
      id: operation_id,
      kind: :validation,
      drive_index: drive_index,
      port: port,
      owner_pid: self(),
      rip_id: rip_id
    })
  end

  defp process_record({:exit, code}, _exit_code, _drive_index, _operation_id), do: code

  defp process_record(record, exit_code, drive_index, operation_id) do
    case Parser.parse_line(record) do
      nil ->
        :ok

      message ->
        MasterStatus.ripper_log_message(message,
          drive_index: drive_index,
          operation: :validation,
          operation_id: operation_id
        )
    end

    exit_code
  end

  defp fingerprint_matches?(drive_index, expected_fingerprint) do
    case State.get_drive_by_index(MasterStatus.get_state().ripper_state, drive_index) do
      %{disc: %{titles: titles} = disc} when map_size(titles) > 0 ->
        if disc_contains_fingerprint?(disc, titles, expected_fingerprint) do
          {:ok, drive_index}
        else
          {:error, :disc_mismatch}
        end

      _ ->
        {:error, :disc_missing}
    end
  end

  defp disc_contains_fingerprint?(disc, titles, expected_fingerprint) do
    Enum.any?(titles, &title_matches_fingerprint?(&1, disc, expected_fingerprint))
  end

  defp title_matches_fingerprint?({_index, title}, disc, expected_fingerprint) do
    RipFingerprint.from_disc_title(disc, title).fingerprint == expected_fingerprint
  end
end
