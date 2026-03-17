defmodule Jack.Makemkvcon.RipManager do
  @moduledoc """
  GenServer that manages active rip jobs.
  Spawns makemkvcon processes and tracks progress, broadcasting updates via PubSub.
  """

  use GenServer
  require Logger

  alias Jack.Makemkvcon.Executor
  alias Jack.Media
  alias Jack.Media.RipInspector

  @topic "rip_jobs"

  defmodule Job do
    @moduledoc "Represents an active rip job."

    defstruct [
      :id,
      :rip_id,
      :user_id,
      :drive_index,
      :disc_name,
      :titles,
      :title_sizes,
      :title_names,
      :title_filenames,
      :rip_map,
      :output_path,
      :status,
      :current_title,
      :current_item_name,
      :title_progress,
      :total_progress,
      :error_message,
      :started_at,
      :pid,
      :os_pid
    ]

    @type t :: %__MODULE__{
            id: String.t(),
            rip_id: String.t(),
            user_id: String.t(),
            drive_index: non_neg_integer(),
            disc_name: String.t(),
            titles: [non_neg_integer()],
            title_sizes: %{non_neg_integer() => non_neg_integer()},
            title_names: %{non_neg_integer() => String.t()},
            title_filenames: %{non_neg_integer() => String.t()},
            rip_map: %{non_neg_integer() => non_neg_integer()},
            output_path: String.t(),
            status: :starting | :ripping | :completed | :failed | :cancelled,
            current_title: non_neg_integer() | nil,
            current_item_name: String.t() | nil,
            title_progress: float(),
            total_progress: float(),
            error_message: String.t() | nil,
            started_at: DateTime.t(),
            pid: pid() | nil,
            os_pid: non_neg_integer() | nil
          }
  end

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def start_rip(
        user_scope,
        drive_index,
        disc_name,
        title_indices,
        output_path,
        title_sizes \\ %{}
      ) do
    GenServer.call(
      __MODULE__,
      {:start_rip, user_scope, drive_index, disc_name, title_indices, output_path, title_sizes}
    )
  end

  def get_jobs do
    GenServer.call(__MODULE__, :get_jobs)
  end

  def get_job(job_id) do
    GenServer.call(__MODULE__, {:get_job, job_id})
  end

  def cancel_rip(job_id) do
    GenServer.call(__MODULE__, {:cancel_rip, job_id})
  end

  def delete_rip(job_id) do
    GenServer.call(__MODULE__, {:delete_rip, job_id})
  end

  def subscribe do
    Phoenix.PubSub.subscribe(Jack.PubSub, @topic)
  end

  def unsubscribe do
    Phoenix.PubSub.unsubscribe(Jack.PubSub, @topic)
  end

  def reset do
    GenServer.cast(__MODULE__, :reset)
  end

  @impl true
  def init(_opts) do
    {:ok, %{jobs: %{}}}
  end

  @impl true
  def handle_call(
        {:start_rip, user_scope, drive_index, disc_name, title_indices, output_path, title_sizes},
        _from,
        state
      ) do
    case create_rip_records(user_scope, disc_name, drive_index, title_indices, output_path) do
      {:ok, rips} ->
        job_id = generate_job_id()
        rip_map = Map.new(rips, &{&1.title_index, &1.id})

        job = %Job{
          id: job_id,
          rip_id: hd(rips).id,
          user_id: user_scope.user.id,
          drive_index: drive_index,
          disc_name: disc_name,
          titles: title_indices,
          title_sizes: title_sizes,
          title_names: %{},
          title_filenames: %{},
          rip_map: rip_map,
          output_path: output_path,
          status: :starting,
          current_title: nil,
          current_item_name: nil,
          title_progress: 0.0,
          total_progress: 0.0,
          started_at: DateTime.utc_now(),
          pid: nil
        }

        task_pid = spawn_rip_task(job)
        job_with_pid = %{job | pid: task_pid}
        broadcast_job_update(job_with_pid)

        {:reply, {:ok, job_id}, %{state | jobs: Map.put(state.jobs, job_id, job_with_pid)}}

      {:error, changeset} ->
        {:reply, {:error, changeset}, state}
    end
  end

  @impl true
  def handle_call(:get_jobs, _from, state) do
    {:reply, Map.values(state.jobs), state}
  end

  @impl true
  def handle_call({:get_job, job_id}, _from, state) do
    {:reply, Map.get(state.jobs, job_id), state}
  end

  @impl true
  def handle_call({:cancel_rip, job_id}, _from, state) do
    case Map.get(state.jobs, job_id) do
      nil ->
        {:reply, {:error, :not_found}, state}

      job ->
        if job.pid && Process.alive?(job.pid) do
          Logger.info("Cancelling rip job #{job_id}, killing PID #{inspect(job.pid)}")
          Process.exit(job.pid, :kill)
        end

        kill_os_process(job.os_pid)
        safe_update_rip_status(job.rip_id, :cancelled)

        updated_job = %{job | status: :cancelled, pid: nil}
        broadcast_job_update(updated_job)

        {:reply, :ok, %{state | jobs: Map.put(state.jobs, job_id, updated_job)}}
    end
  end

  @impl true
  def handle_call({:delete_rip, job_id}, _from, state) do
    case Map.get(state.jobs, job_id) do
      nil ->
        {:reply, {:error, :not_found}, state}

      job ->
        if job.pid && Process.alive?(job.pid) do
          Logger.info("Deleting rip job #{job_id}, killing PID #{inspect(job.pid)}")
          Process.exit(job.pid, :kill)
        end

        kill_os_process(job.os_pid)
        safe_delete_rip(job.rip_id)
        delete_output_files(job.output_path)

        {_, new_jobs} = Map.pop(state.jobs, job_id)
        Phoenix.PubSub.broadcast(Jack.PubSub, @topic, {:rip_job_deleted, job_id})

        {:reply, :ok, %{state | jobs: new_jobs}}
    end
  end

  @impl true
  def handle_cast(:reset, _state) do
    {:noreply, %{jobs: %{}}}
  end

  @impl true
  def handle_info({:rip_os_pid, job_id, os_pid}, state) do
    case Map.get(state.jobs, job_id) do
      nil ->
        {:noreply, state}

      job ->
        updated_job = %{job | os_pid: os_pid}
        {:noreply, %{state | jobs: Map.put(state.jobs, job_id, updated_job)}}
    end
  end

  @impl true
  def handle_info({:rip_progress, job_id, progress_data}, state) do
    case Map.get(state.jobs, job_id) do
      nil ->
        {:noreply, state}

      job ->
        updated_job = update_job_progress(job, progress_data)
        broadcast_job_update(updated_job)
        {:noreply, %{state | jobs: Map.put(state.jobs, job_id, updated_job)}}
    end
  end

  @impl true
  def handle_info({:rip_complete, job_id, result}, state) do
    case Map.get(state.jobs, job_id) do
      nil ->
        {:noreply, state}

      job ->
        {status, error} =
          case result do
            {:ok, _} ->
              {:completed, nil}

            {:error, msg} ->
              Logger.error("Rip job #{job_id} (#{job.disc_name}) failed:\n#{msg}")
              {:failed, msg}
          end

        safe_update_rip_status(job.rip_id, status, error)
        maybe_update_rip_media_details(job, status)

        updated_job = %{job | status: status, error_message: error}
        broadcast_job_update(updated_job)

        {:noreply, %{state | jobs: Map.put(state.jobs, job_id, updated_job)}}
    end
  end

  defp create_rip_records(user_scope, disc_name, drive_index, title_indices, output_path) do
    attrs_list =
      Enum.map(title_indices, fn title_index ->
        %{
          disc_name: disc_name,
          title_name: "Title #{title_index + 1}",
          output_path: title_output_path(output_path, title_index),
          status: :pending,
          drive_index: drive_index,
          title_index: title_index,
          titles: %{selected: [title_index], count: 1}
        }
      end)

    case Media.create_rips_for_titles(user_scope, attrs_list) do
      {:ok, rips} -> {:ok, rips}
      {:error, changeset} -> {:error, changeset}
    end
  end

  defp generate_job_id do
    :crypto.strong_rand_bytes(16) |> Base.encode16(case: :lower)
  end

  defp spawn_rip_task(job) do
    parent = self()

    pid =
      spawn(fn ->
        # Trap exits so we can clean up the port (and thus kill makemkvcon) on cancel.
        Process.flag(:trap_exit, true)

        try do
          send(
            parent,
            {:rip_progress, job.id, %{status: :ripping, current_title: hd(job.titles)}}
          )

          safe_update_rip_status(job.rip_map[hd(job.titles)], :ripping)

          result = run_rip_with_progress(job, parent)

          send(parent, {:rip_complete, job.id, result})
        rescue
          e ->
            Logger.error("Rip job #{job.id} rescue: #{inspect(e)}")
            send(parent, {:rip_complete, job.id, {:error, "Process terminated: #{inspect(e)}"}})
        catch
          :exit, reason ->
            Logger.info("Rip job #{job.id} cancelled (exit: #{inspect(reason)})")

          what, value ->
            Logger.error("Rip job #{job.id} caught #{what}: #{inspect(value)}")

            send(
              parent,
              {:rip_complete, job.id, {:error, "Process error: #{inspect({what, value})}"}}
            )
        end
      end)

    pid
  end

  defp safe_update_rip_status(rip_id, status, error_message \\ nil) do
    update_rip_status(rip_id, status, error_message)
  rescue
    _ -> {:error, :failed}
  catch
    _, _ -> {:error, :failed}
  end

  defp run_rip_with_progress(job, parent) do
    Executor.rip(
      job.drive_index,
      job.titles,
      job.output_path,
      parent: parent,
      job_id: job.id,
      title_sizes: job.title_sizes
    )
  end

  defp update_job_progress(job, progress_data) do
    current_title = progress_data[:current_title] || job.current_title
    current_item_name = progress_data[:current_item_name]
    output_filename = progress_data[:output_filename]

    if current_title && job.rip_map[current_title] do
      safe_update_rip_status(job.rip_map[current_title], :ripping)
    end

    job
    |> Map.put(:title_progress, progress_data[:title_progress] || job.title_progress)
    |> Map.put(:total_progress, progress_data[:total_progress] || job.total_progress)
    |> Map.put(:current_item_name, current_item_name || job.current_item_name)
    |> Map.put(:current_title, current_title)
    |> Map.put(:status, progress_data[:status] || job.status)
    |> maybe_store_title_name(current_title, current_item_name)
    |> maybe_store_output_filename(current_title, output_filename)
  end

  defp maybe_store_title_name(job, nil, _), do: job
  defp maybe_store_title_name(job, _, nil), do: job

  defp maybe_store_title_name(job, current_title, current_item_name) do
    %{job | title_names: Map.put(job.title_names, current_title, current_item_name)}
  end

  defp maybe_store_output_filename(job, nil, _), do: job
  defp maybe_store_output_filename(job, _, nil), do: job

  defp maybe_store_output_filename(job, current_title, output_filename) do
    %{job | title_filenames: Map.put(job.title_filenames, current_title, output_filename)}
  end

  defp update_rip_status(rip_id, status, error_message) do
    Media.update_rip_status(rip_id, status, error_message)
  end

  defp maybe_update_rip_media_details(job, :completed) do
    Enum.each(job.titles, fn title_index ->
      rip_id = job.rip_map[title_index]
      output_path = title_output_path(job.output_path, title_index)

      safe_update_rip_status(rip_id, :completed)

      case RipInspector.inspect_output(output_path) do
        {:ok, attrs} ->
          attrs =
            attrs
            |> maybe_add_title_name(job.title_names, title_index)
            |> maybe_add_title_filename(job.title_filenames, title_index, output_path)

          Media.update_rip_media_details(rip_id, attrs)

        {:error, reason} ->
          RipInspector.log_failure(job.id, output_path, reason)
          :ok
      end
    end)
  end

  defp maybe_update_rip_media_details(job, status) when status in [:failed, :cancelled] do
    Enum.each(job.titles, fn title_index ->
      safe_update_rip_status(job.rip_map[title_index], status)
    end)

    :ok
  end

  defp maybe_update_rip_media_details(_job, _status), do: :ok

  defp maybe_add_title_name(attrs, title_names, title_index) do
    case Map.fetch(title_names, title_index) do
      {:ok, title_name} -> Map.put(attrs, :title_name, title_name)
      :error -> attrs
    end
  end

  defp maybe_add_title_filename(attrs, title_filenames, title_index, output_path) do
    case Map.fetch(title_filenames, title_index) do
      {:ok, filename} when is_binary(filename) and filename != "" ->
        Map.put(attrs, :file_path, Path.join(output_path, filename))

      :error ->
        attrs
    end
  end

  defp broadcast_job_update(job) do
    Phoenix.PubSub.broadcast(Jack.PubSub, @topic, {:rip_job_updated, job})
  end

  defp safe_delete_rip(rip_id) do
    Media.delete_rip(rip_id)
  rescue
    _ -> {:error, :not_found}
  catch
    _, _ -> {:error, :not_found}
  end

  defp kill_os_process(nil), do: :ok

  defp kill_os_process(os_pid) do
    Logger.info("Sending SIGKILL to makemkvcon OS PID #{os_pid}")
    System.cmd("kill", ["-9", to_string(os_pid)], stderr_to_stdout: true)
  rescue
    _ -> :ok
  end

  defp delete_output_files(output_path) do
    case File.rm_rf(output_path) do
      {:ok, _} ->
        Logger.info("Deleted output files at #{output_path}")

      {:error, reason, _} ->
        Logger.warning("Failed to delete output files at #{output_path}: #{inspect(reason)}")
    end
  end

  defp title_output_path(base_output_path, title_index) do
    Path.join(base_output_path, "title_#{title_index + 1}")
  end
end
