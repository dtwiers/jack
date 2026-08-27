defmodule JackWeb.StatusSummary do
  @moduledoc false

  alias Jack.MasterStatus
  alias Jack.Ripper.State, as: RipperState

  def from_master_status(%MasterStatus{} = state, rips \\ []) do
    scan_status = state.ripper_state.system.status
    scan_progress = state.ripper_state.system.progress

    info_operation = MasterStatus.active_ripper_operation(state, :info)
    info_drive = info_drive(state.ripper_state, info_operation)
    info_progress = info_drive_progress(info_drive)
    info_status = info_op_status(info_operation)

    {drive_status, drive_current_pct, drive_overall_pct, drive_show_overall?} =
      drive_status_tuple(scan_status, scan_progress, info_status, info_progress)

    %{
      drive_status: drive_status,
      drive_label: drive_label(drive_status, scan_progress, info_progress),
      drive_subtext: drive_subtext(drive_status, scan_progress, info_progress, drive_current_pct),
      drive_current_progress: drive_current_pct,
      drive_overall_progress: drive_overall_pct,
      drive_show_overall?: drive_show_overall?,
      drive_spinning?: drive_status in [:scanning, :disc_scanning],
      drive_cancellable?: drive_status in [:scanning, :disc_scanning],
      encode_status: :idle,
      encode_label: "No active jobs",
      encode_jobs: []
    }
    |> Map.merge(rip_summary(state, rips))
  end

  def format_pct(value) when is_float(value) do
    :erlang.float_to_binary(value, [{:decimals, 0}])
  end

  def format_pct(_), do: "0"

  defp drive_label(:scanning, scan_progress, _info_progress) do
    if is_binary(scan_progress.current_task) do
      scan_progress.current_task
    else
      "Scanning drives..."
    end
  end

  defp drive_label(:disc_scanning, _scan_progress, info_progress) do
    cond do
      is_binary(Map.get(info_progress, :current_task)) -> Map.get(info_progress, :current_task)
      is_binary(Map.get(info_progress, :overall_task)) -> Map.get(info_progress, :overall_task)
      true -> "Scanning disc..."
    end
  end

  defp drive_label(:success, _, _), do: "Complete"
  defp drive_label(:cancelled, _, _), do: "Cancelled"
  defp drive_label(:error, _, _), do: "Error"
  defp drive_label(:idle, _, _), do: "Idle"

  defp drive_subtext(:scanning, scan_progress, _info_progress, pct) when is_float(pct) do
    if is_binary(scan_progress.current_task) do
      "#{format_pct(pct)}%"
    else
      "Drive Scan · #{format_pct(pct)}%"
    end
  end

  defp drive_subtext(:scanning, scan_progress, _info_progress, _pct) do
    if is_binary(scan_progress.current_task) and String.length(scan_progress.current_task) > 0 do
      scan_progress.current_task
    else
      "Drive Scan"
    end
  end

  defp drive_subtext(:disc_scanning, _scan_progress, info_progress, pct) when is_float(pct) do
    task = Map.get(info_progress, :current_task)

    if is_binary(task) and String.length(task) > 0 do
      task
    else
      "Disc Scan · #{format_pct(pct)}%"
    end
  end

  defp drive_subtext(:disc_scanning, _scan_progress, info_progress, _pct) do
    task = Map.get(info_progress, :current_task)

    if is_binary(task) and String.length(task) > 0 do
      task
    else
      "Disc Scan"
    end
  end

  defp drive_subtext(:success, _, _, _), do: "Done"
  defp drive_subtext(:cancelled, _, _, _), do: ""
  defp drive_subtext(:error, _, _, _), do: ""
  defp drive_subtext(:idle, _, _, _), do: ""

  defp drive_status_tuple(scan_status, scan_progress, info_status, info_progress) do
    cond do
      scan_status == :in_progress ->
        pct = normalize_progress(scan_progress.current_progress, scan_progress.max)
        {:scanning, pct, nil, false}

      info_status == :running ->
        current =
          normalize_progress(
            Map.get(info_progress, :current_progress),
            Map.get(info_progress, :max)
          )

        overall =
          normalize_progress(
            Map.get(info_progress, :total_progress),
            Map.get(info_progress, :max)
          )

        {:disc_scanning, current, overall, true}

      true ->
        {terminal_drive_status(scan_status, info_status), nil, nil, false}
    end
  end

  defp terminal_drive_status(scan_status, info_status) do
    cond do
      scan_status == :success || info_status == :completed -> :success
      scan_status == :cancelled || info_status == :cancelled -> :cancelled
      scan_status == :error || info_status == :error -> :error
      true -> :idle
    end
  end

  defp info_drive(_ripper_state, nil), do: nil

  defp info_drive(ripper_state, info_operation),
    do: RipperState.get_drive_by_index(ripper_state, info_operation.drive_index)

  defp info_drive_progress(nil), do: %{}
  defp info_drive_progress(%{operation: %{progress: progress}}), do: progress || %{}
  defp info_drive_progress(_), do: %{}

  defp info_op_status(nil), do: :not_started
  defp info_op_status(%{status: status}) when not is_nil(status), do: status
  defp info_op_status(_), do: :not_started

  defp normalize_progress(nil, _max), do: nil
  defp normalize_progress(_value, nil), do: nil
  defp normalize_progress(_value, 0), do: nil

  defp normalize_progress(value, max) when is_number(value) and is_number(max),
    do: value / max * 100.0

  defp rip_summary(state, rips) do
    active_rip =
      case active_hardware_rip(state, rips) do
        nil -> Enum.find(rips, &active_rip?/1)
        rip -> rip
      end

    %{
      active_rip: active_rip,
      rip_status: if(active_rip, do: active_rip.status, else: :idle),
      rip_label: rip_label(active_rip),
      rip_subtext: rip_subtext(active_rip),
      rip_progress: rip_progress(active_rip),
      rip_cancellable?: not is_nil(active_rip) and cancellable_rip?(active_rip)
    }
  end

  defp active_hardware_rip(state, rips) do
    operation =
      state.active_ripper_operations
      |> Map.values()
      |> Enum.find(fn operation ->
        operation.status == :running and operation.kind in [:validation, :rip] and
          not is_nil(operation.rip_id)
      end)

    rip_id = if operation, do: operation.rip_id
    Enum.find(rips, &(&1.id == rip_id))
  end

  defp active_rip?(rip),
    do:
      rip.status in [
        :pending,
        :validating_disc,
        :waiting_for_disc,
        :ripping,
        :retrying,
        :cancelling
      ]

  defp cancellable_rip?(rip),
    do: rip.status in [:pending, :validating_disc, :waiting_for_disc, :ripping, :retrying]

  defp rip_label(nil), do: "No active rip"

  defp rip_label(rip) do
    rip.current_task || rip.overall_task || rip.disc_name || "Rip in progress"
  end

  defp rip_subtext(nil), do: "Waiting for a queued rip"

  defp rip_subtext(rip) do
    attempt =
      if rip.current_attempt,
        do: "Attempt #{rip.current_attempt}",
        else: rip_status_label(rip.status)

    "#{rip.disc_name || "Untitled disc"} - #{attempt}"
  end

  defp rip_progress(nil), do: nil
  defp rip_progress(rip), do: rip.overall_progress_percent || rip.current_progress_percent

  defp rip_status_label(:pending), do: "Queued"
  defp rip_status_label(:validating_disc), do: "Validating disc"
  defp rip_status_label(:waiting_for_disc), do: "Waiting for disc"
  defp rip_status_label(:ripping), do: "Ripping"
  defp rip_status_label(:retrying), do: "Retrying"
  defp rip_status_label(:cancelling), do: "Cancelling"
  defp rip_status_label(_), do: "Active"
end
