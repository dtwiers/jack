defmodule Jack.Ripper.MakeMKVDiscValidator do
  @moduledoc false

  @behaviour Jack.Ripper.DiscValidator

  alias Jack.MasterStatus
  alias Jack.Media.RipFingerprint
  alias Jack.Ripper.{Operation, Parser, ProcessRunner, State}

  @prelude ~w(-r --messages=-stdout --progress=-stdout)

  @impl true
  def validate(drive_index, expected_fingerprint, opts \\ []) do
    operation_id = make_ref()

    case scan_disc(drive_index, operation_id, opts) do
      0 -> fingerprint_matches?(drive_index, expected_fingerprint)
      {:error, _reason} = error -> error
      exit_code when is_integer(exit_code) -> {:error, {:validation_failed, exit_code}}
      _ -> {:error, :validation_incomplete}
    end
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
          :ok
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
