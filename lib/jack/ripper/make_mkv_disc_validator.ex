defmodule Jack.Ripper.MakeMKVDiscValidator do
  @moduledoc false

  @behaviour Jack.Ripper.DiscValidator

  alias Jack.MasterStatus
  alias Jack.Media.RipFingerprint
  alias Jack.Ripper.{Operation, Parser, ProcessRunner, State}

  @prelude ~w(-r --messages=-stdout --progress=-stdout)

  @impl true
  def validate(drive_index, expected_fingerprint) do
    operation_id = make_ref()

    result =
      try do
        ProcessRunner.stream(
          fn port ->
            MasterStatus.register_ripper_operation(%Operation{
              id: operation_id,
              kind: :validation,
              drive_index: drive_index,
              port: port,
              owner_pid: self()
            })
          end,
          @prelude ++ ["info", "disc:#{drive_index}"]
        )
        |> Enum.reduce(nil, fn record, exit_code ->
          case record do
            {:exit, code} -> code
            _ ->
              case Parser.parse_line(record) do
                nil -> :ok
                message -> MasterStatus.ripper_log_message(message, drive_index: drive_index, operation: :info)
              end

              exit_code
          end
        end)
      rescue
        error -> {:error, {:validation_launch_failed, Exception.message(error)}}
      after
        MasterStatus.complete_ripper_operation(operation_id)
      end

    case result do
      0 -> fingerprint_matches?(drive_index, expected_fingerprint)
      {:error, _reason} = error -> error
      _ -> {:error, :disc_missing}
    end
  end

  defp fingerprint_matches?(drive_index, expected_fingerprint) do
    case State.get_drive_by_index(MasterStatus.get_state().ripper_state, drive_index) do
      %{disc: %{titles: titles} = disc} when map_size(titles) > 0 ->
        if Enum.any?(titles, fn {_index, title} ->
             RipFingerprint.from_disc_title(disc, title).fingerprint == expected_fingerprint
           end) do
          :ok
        else
          {:error, :disc_mismatch}
        end

      _ ->
        {:error, :disc_missing}
    end
  end
end
