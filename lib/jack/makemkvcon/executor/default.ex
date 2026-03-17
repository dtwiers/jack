defmodule Jack.Makemkvcon.Executor.Default do
  @moduledoc """
  Default executor that calls makemkvcon directly.
  """

  @behaviour Jack.Makemkvcon.Executor

  alias Jack.Makemkvcon.{Messages.ProgressBarValues, Runner, State}

  @impl true
  def info(drive, opts \\ []) do
    callback = Keyword.get(opts, :callback)
    result = Runner.get_drive_info(drive, callback)
    result.state
  end

  @impl true
  def scan(opts \\ []) do
    callback = Keyword.get(opts, :callback)
    result = Runner.scan_drives(callback)
    result.state
  end

  @impl true
  def rip(drive, titles, output_path, opts \\ []) do
    File.mkdir_p!(output_path)

    title_list = if is_list(titles), do: titles, else: [titles]
    parent = Keyword.get(opts, :parent)
    job_id = Keyword.get(opts, :job_id)
    title_sizes = Keyword.get(opts, :title_sizes, %{})

    results =
      Enum.map(title_list, fn title ->
        rip_single_title(drive, title, output_path, title_list, parent, job_id, title_sizes)
      end)

    handle_rip_results(results)
  end

  defp rip_single_title(drive, title, output_path, title_list, parent, job_id, title_sizes) do
    send_initial_progress(parent, job_id, title)

    callback = build_progress_callback(title_list, title, parent, job_id, title_sizes)
    result = Runner.rip(drive, [title], output_path, callback: callback)

    {title, result.exit_code, result}
  end

  defp send_initial_progress(parent, job_id, title) do
    if parent && job_id do
      send(
        parent,
        {:rip_progress, job_id,
         %{
           status: :ripping,
           current_title: title,
           title_progress: 0.0,
           total_progress: 0.0,
           current_item_name: nil
         }}
      )
    end
  end

  defp build_progress_callback(title_list, title, parent, job_id, title_sizes) do
    fn
      {:port_opened, _port, os_pid} ->
        if parent && job_id do
          send(parent, {:rip_os_pid, job_id, os_pid})
        end

      {:progress, %State{} = state, message} ->
        require Logger

        if match?(%ProgressBarValues{}, message),
          do:
            Logger.debug(
              "PRGV received: #{inspect(message)}, state.progress.values=#{inspect(state.progress.values)}"
            )

        if parent && job_id && match?(%ProgressBarValues{}, message) do
          send_progress_update(state, title_list, title, parent, job_id, title_sizes)
        end
    end
  end

  defp send_progress_update(state, title_list, title, parent, job_id, title_sizes) do
    title_percent = calculate_title_percent(state)
    current_item_name = state.progress && state.progress.current && state.progress.current.name
    total_percent = calculate_weighted_total(title_list, title, title_percent, title_sizes)

    output_filename =
      case state.disc && state.disc.titles do
        titles when is_map(titles) ->
          case Map.get(titles, title) do
            nil -> nil
            title_struct -> title_struct.output_filename
          end

        _ ->
          nil
      end

    send(
      parent,
      {:rip_progress, job_id,
       %{
         status: :ripping,
         current_title: title,
         title_progress: title_percent,
         total_progress: total_percent,
         current_item_name: current_item_name,
         output_filename: output_filename
       }}
    )
  end

  defp calculate_title_percent(state) do
    if state.progress && state.progress.values do
      (state.progress.values.current / state.progress.values.max * 100) |> Float.round(1)
    else
      0.0
    end
  end

  defp calculate_weighted_total(title_list, current_title, title_percent, title_sizes) do
    if title_sizes == %{} or title_list == [] do
      idx = Enum.find_index(title_list, &(&1 == current_title)) || 0
      ((idx * 100 + title_percent) / max(length(title_list), 1)) |> Float.round(1)
    else
      total_size = title_sizes |> Map.values() |> Enum.sum()

      if total_size == 0 do
        0.0
      else
        completed_percent =
          calculate_completed_percent(title_list, current_title, title_sizes, total_size)

        current_contribution =
          calculate_current_contribution(title_sizes, current_title, title_percent, total_size)

        (completed_percent + current_contribution) |> Float.round(1)
      end
    end
  end

  defp calculate_completed_percent(title_list, current_title, title_sizes, total_size) do
    completed_titles = Enum.take_while(title_list, &(&1 != current_title))

    completed_size =
      Enum.reduce(completed_titles, 0, fn t, acc -> Map.get(title_sizes, t, 0) + acc end)

    completed_size / total_size * 100
  end

  defp calculate_current_contribution(title_sizes, current_title, title_percent, total_size) do
    current_size = Map.get(title_sizes, current_title, 0)
    current_size / total_size * 100 * (title_percent / 100)
  end

  defp handle_rip_results(results) do
    failures = Enum.filter(results, fn {_, exit_code, _} -> exit_code != 0 end)

    if failures == [] do
      {:ok, "Rip completed successfully"}
    else
      error_msg =
        failures
        |> Enum.map_join("\n", fn {title, exit_code, _} ->
          "Title #{title} failed with exit code #{exit_code}"
        end)

      {:error, error_msg}
    end
  end
end
