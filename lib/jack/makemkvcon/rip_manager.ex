defmodule Jack.Makemkvcon.RipManager do
  @moduledoc """
  GenServer that manages active rip jobs.
  Spawns makemkvcon processes and tracks progress, broadcasting updates via PubSub.
  """

  use GenServer

  alias Jack.Makemkvcon.Executor
  alias Jack.Media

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
      :output_path,
      :status,
      :current_title,
      :title_progress,
      :total_progress,
      :error_message,
      :started_at
    ]

    @type t :: %__MODULE__{
            id: String.t(),
            rip_id: String.t(),
            user_id: String.t(),
            drive_index: non_neg_integer(),
            disc_name: String.t(),
            titles: [non_neg_integer()],
            output_path: String.t(),
            status: :starting | :ripping | :completed | :failed,
            current_title: non_neg_integer() | nil,
            title_progress: float(),
            total_progress: float(),
            error_message: String.t() | nil,
            started_at: DateTime.t()
          }
  end

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def start_rip(user_scope, drive_index, disc_name, title_indices, output_path) do
    GenServer.call(
      __MODULE__,
      {:start_rip, user_scope, drive_index, disc_name, title_indices, output_path}
    )
  end

  def get_jobs do
    GenServer.call(__MODULE__, :get_jobs)
  end

  def get_job(job_id) do
    GenServer.call(__MODULE__, {:get_job, job_id})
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
  def handle_call(:get_jobs, _from, state) do
    {:reply, Map.values(state.jobs), state}
  end

  @impl true
  def handle_call({:get_job, job_id}, _from, state) do
    {:reply, Map.get(state.jobs, job_id), state}
  end

  @impl true
  def handle_call(
        {:start_rip, user_scope, drive_index, disc_name, title_indices, output_path},
        _from,
        state
      ) do
    case create_rip_record(user_scope, disc_name, drive_index, title_indices, output_path) do
      {:ok, rip} ->
        job_id = generate_job_id()

        job = %Job{
          id: job_id,
          rip_id: rip.id,
          user_id: user_scope.user.id,
          drive_index: drive_index,
          disc_name: disc_name,
          titles: title_indices,
          output_path: output_path,
          status: :starting,
          current_title: nil,
          title_progress: 0.0,
          total_progress: 0.0,
          started_at: DateTime.utc_now()
        }

        spawn_rip_task(job, rip)
        broadcast_job_update(job)

        {:reply, {:ok, job_id}, %{state | jobs: Map.put(state.jobs, job_id, job)}}

      {:error, changeset} ->
        {:reply, {:error, changeset}, state}
    end
  end

  @impl true
  def handle_cast(:reset, _state) do
    {:noreply, %{jobs: %{}}}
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
            {:ok, _} -> {:completed, nil}
            {:error, msg} -> {:failed, msg}
          end

        safe_update_rip_status(job.rip_id, status)

        updated_job = %{job | status: status, error_message: error}
        broadcast_job_update(updated_job)

        {:noreply, %{state | jobs: Map.put(state.jobs, job_id, updated_job)}}
    end
  end

  defp create_rip_record(user_scope, disc_name, drive_index, title_indices, output_path) do
    attrs = %{
      disc_name: disc_name,
      output_path: output_path,
      status: :pending,
      drive_index: drive_index,
      titles: %{selected: title_indices, count: length(title_indices)}
    }

    Media.create_rip(user_scope, attrs)
  end

  defp generate_job_id do
    :crypto.strong_rand_bytes(16) |> Base.encode16(case: :lower)
  end

  defp spawn_rip_task(job, rip) do
    parent = self()

    spawn(fn ->
      try do
        send(parent, {:rip_progress, job.id, %{status: :ripping, current_title: hd(job.titles)}})

        safe_update_rip_status(rip.id, :ripping)

        result = run_rip_with_progress(job, parent)

        send(parent, {:rip_complete, job.id, result})
      rescue
        _ -> send(parent, {:rip_complete, job.id, {:error, "Process terminated"}})
      catch
        :exit, _ -> send(parent, {:rip_complete, job.id, {:error, "Process exited"}})
      end
    end)
  end

  defp safe_update_rip_status(rip_id, status) do
    update_rip_status(rip_id, status)
  rescue
    _ -> {:error, :failed}
  catch
    _, _ -> {:error, :failed}
  end

  defp run_rip_with_progress(job, _parent) do
    result = Executor.rip(job.drive_index, job.titles, job.output_path)

    case result do
      {:ok, output} ->
        {:ok, output}

      {:error, output} ->
        {:error, output}
    end
  end

  defp update_job_progress(job, progress_data) do
    %{job | title_progress: progress_data[:title_progress] || job.title_progress}
    |> Map.put(:total_progress, progress_data[:total_progress] || job.total_progress)
    |> Map.put(:current_title, progress_data[:current_title] || job.current_title)
    |> Map.put(:status, progress_data[:status] || job.status)
  end

  defp update_rip_status(rip_id, status) do
    Media.update_rip_status(rip_id, status)
  end

  defp broadcast_job_update(job) do
    Phoenix.PubSub.broadcast(Jack.PubSub, @topic, {:rip_job_updated, job})
  end
end
