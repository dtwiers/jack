defmodule Jack.Media.Ripping do
  @moduledoc false

  import Ecto.Query

  alias Ecto.Multi
  alias Jack.Media
  alias Jack.Media.{Rip, RipAttempt}
  alias Jack.Repo
  alias Jack.Ripper.Staging

  @immediate_cancel_statuses [:pending, :waiting_for_disc, :retrying]
  @running_statuses [:validating_disc, :ripping]
  @terminal_statuses [:completed, :failed, :cancelled]
  @progress_interval_seconds 2

  def active_status?(status), do: status not in @terminal_statuses
  def terminal_status?(status), do: status in @terminal_statuses
  def queued_cancellable?(status), do: status in @immediate_cancel_statuses

  def claim(rip_id, job_id) do
    transition(rip_id, fn rip ->
      if rip.active_job_id == job_id and rip.status in [:pending, :retrying, :waiting_for_disc] do
        {:ok, %{status: :validating_disc, current_task: "Validating expected disc"}}
      else
        {:error, :not_eligible}
      end
    end)
  end

  def begin_waiting_for_disc(rip_id, reason \\ :disc_missing, now \\ DateTime.utc_now(:second)) do
    transition(rip_id, fn rip ->
      if rip.status in [:validating_disc, :retrying] do
        {:ok,
         %{
           status: :waiting_for_disc,
           waiting_for_disc_since: rip.waiting_for_disc_since || now,
           current_task: waiting_task(reason)
         }}
      else
        {:error, :not_eligible}
      end
    end)
  end

  def begin_attempt(rip_id, output_directory, now \\ DateTime.utc_now(:second)) do
    transaction(rip_id, fn rip ->
      if rip.status in [:pending, :validating_disc, :retrying] do
        create_attempt_and_start_rip(rip, output_directory, now)
      else
        {:error, :not_eligible}
      end
    end)
    |> broadcast_result()
    |> case do
      {:ok, %{attempt: attempt}} -> {:ok, attempt}
      other -> other
    end
  end

  def start_attempt(rip_id, attempt_id, now \\ DateTime.utc_now(:second)) do
    update_attempt(rip_id, attempt_id, %{status: :ripping, started_at: now})
  end

  def finish_attempt(rip_id, attempt_id, status, error_message \\ nil, attrs \\ %{}) do
    now = DateTime.utc_now(:second)

    update_attempt(rip_id, attempt_id, %{
      status: status,
      error_message: error_message,
      finished_at: now,
      exit_code: attrs[:exit_code],
      validation_result: attrs[:validation_result]
    })
  end

  def validate_attempt_output(rip_id, attempt_id) do
    update_attempt(rip_id, attempt_id, %{status: :validating_output})
  end

  def complete_attempt_and_rip(rip_id, attempt_id, attrs) do
    now = DateTime.utc_now(:second)

    transaction(rip_id, fn rip ->
      if rip.status in [:cancelling, :cancelled] do
        {:error, :cancellation_requested}
      else
        complete_attempt_for_rip(rip, attempt_id, attrs, now)
      end
    end)
    |> broadcast_result()
    |> unwrap_rip()
  end

  def record_progress(rip_id, attrs, now \\ DateTime.utc_now(:second)) do
    transaction(rip_id, fn rip ->
      attrs = throttled_progress_attrs(rip, attrs, now)

      if attrs == %{} do
        {:ok, rip}
      else
        Repo.update(Rip.progress_changeset(rip, attrs))
      end
    end)
    |> broadcast_result()
    |> unwrap_rip()
  end

  def fail(rip_id, error_message) do
    transition(rip_id, fn rip ->
      if rip.status == :cancelling or rip.status == :cancelled do
        {:error, :cancellation_requested}
      else
        {:ok, terminal_attrs(rip, :failed, error_message)}
      end
    end)
  end

  def complete(rip_id, attrs) do
    transition(rip_id, fn rip ->
      if rip.status == :cancelling or rip.status == :cancelled do
        {:error, :cancellation_requested}
      else
        {:ok,
         terminal_attrs(rip, :completed, nil)
         |> Map.merge(Map.take(attrs, [:encoding, :bit_depth, :hdr, :resolution, :file_path]))
         |> Map.merge(%{
           current_progress_percent: nil,
           overall_progress_percent: nil,
           current_task: nil,
           overall_task: nil,
           last_progress_at: nil
         })}
      end
    end)
  end

  def apply_desired_filename(rip_id) do
    Repo.transaction(fn ->
      with %Rip{} = rip <- locked_rip(rip_id),
           {:ok, updated_rip} <- rename_completed_output(rip) do
        {rip, updated_rip}
      else
        nil -> Repo.rollback(:not_found)
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
    |> case do
      {:ok, {previous_rip, updated_rip}} ->
        if previous_rip.file_path != updated_rip.file_path do
          Media.broadcast_rip({:updated, updated_rip})
        end

        {:ok, updated_rip}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def request_cancellation(rip_id) do
    transition(rip_id, fn rip ->
      cond do
        rip.status in @immediate_cancel_statuses -> {:ok, terminal_attrs(rip, :cancelled, nil)}
        rip.status in @running_statuses -> {:ok, %{status: :cancelling}}
        rip.status == :cancelling -> {:ok, %{}}
        true -> {:error, :not_cancellable}
      end
    end)
  end

  def cancel_queued_rip(rip_id) do
    transition(rip_id, fn rip ->
      if queued_cancellable?(rip.status) do
        {:ok, terminal_attrs(rip, :cancelled, nil)}
      else
        {:error, :not_cancellable}
      end
    end)
  end

  def cancel(rip_id) do
    transition(rip_id, fn rip ->
      cond do
        rip.status == :cancelled -> {:ok, %{}}
        active_status?(rip.status) -> {:ok, terminal_attrs(rip, :cancelled, nil)}
        true -> {:error, :not_cancellable}
      end
    end)
  end

  def retry(rip_id) do
    transition(rip_id, fn rip ->
      if rip.status in [:failed, :cancelled] do
        {:ok,
         %{
           status: :pending,
           cycle_number: rip.cycle_number + 1,
           current_attempt: nil,
           error_message: nil,
           finished_at: nil,
           waiting_for_disc_since: nil,
           active_job_id: nil,
           skip_disc_validation: false
         }}
      else
        {:error, :not_retryable}
      end
    end)
  end

  def retry_automatically(rip_id, error_message) do
    transition(rip_id, fn rip ->
      if rip.status == :ripping do
        {:ok,
         %{
           status: :retrying,
           error_message: error_message,
           skip_disc_validation: false
         }}
      else
        {:error, :not_retryable}
      end
    end)
  end

  def defer_validation(rip_id) do
    transition(rip_id, fn rip ->
      if rip.status == :validating_disc,
        do: {:ok, %{status: :pending}},
        else: {:error, :not_eligible}
    end)
  end

  def check_again(rip_id) do
    transition(rip_id, fn rip ->
      if rip.status == :waiting_for_disc do
        {:ok,
         %{
           status: :pending,
           current_task: "Checking for expected disc",
           skip_disc_validation: false
         }}
      else
        {:error, :not_waiting_for_disc}
      end
    end)
  end

  def cancellation_requested?(rip_id) do
    Repo.exists?(
      from(rip in Rip, where: rip.id == ^rip_id and rip.status in [:cancelling, :cancelled])
    )
  end

  def requeue_after_recovery(rip_id) do
    transition(rip_id, fn rip ->
      if rip.status in [:pending, :validating_disc, :ripping, :retrying] do
        {:ok,
         %{
           status: :pending,
           error_message: nil,
           active_job_id: nil,
           skip_disc_validation: false
         }}
      else
        {:error, :not_recoverable}
      end
    end)
  end

  def set_active_job(rip_id, job_id) do
    transition(rip_id, fn _rip -> {:ok, %{active_job_id: job_id}} end)
  end

  def list_attempts(rip_id) do
    RipAttempt
    |> where([attempt], attempt.rip_id == ^rip_id)
    |> order_by([attempt], asc: attempt.attempt_number)
    |> Repo.all()
  end

  def current_attempt(rip_id) do
    RipAttempt
    |> where([attempt], attempt.rip_id == ^rip_id)
    |> order_by([attempt], desc: attempt.attempt_number)
    |> limit(1)
    |> Repo.one()
  end

  def attempts_in_cycle(rip_id, cycle_number) do
    RipAttempt
    |> where([attempt], attempt.rip_id == ^rip_id and attempt.cycle_number == ^cycle_number)
    |> Repo.aggregate(:count)
  end

  def next_attempt_number(rip_id) do
    Repo.transaction(fn ->
      Rip
      |> where([rip], rip.id == ^rip_id)
      |> lock("FOR UPDATE")
      |> Repo.one!()

      calculate_next_attempt_number(rip_id)
    end)
  end

  defp update_attempt(rip_id, attempt_id, attrs) do
    transaction(rip_id, fn rip ->
      case Repo.get_by(RipAttempt, id: attempt_id, rip_id: rip.id) do
        nil -> {:error, :attempt_not_found}
        attempt -> update_attempt_record(rip, attempt, attrs)
      end
    end)
    |> broadcast_result()
    |> unwrap_result()
  end

  defp transition(rip_id, transition_fun) do
    transaction(rip_id, fn rip ->
      case transition_fun.(rip) do
        {:ok, attrs} -> Repo.update(Rip.lifecycle_changeset(rip, attrs))
        error -> error
      end
    end)
    |> broadcast_result()
    |> unwrap_rip()
  end

  defp transaction(rip_id, fun) do
    Repo.transaction(fn ->
      rip_id
      |> locked_rip()
      |> transaction_result(fun)
    end)
  end

  defp create_attempt_and_start_rip(rip, output_directory, now) do
    attempt_number = calculate_next_attempt_number(rip.id)

    Multi.new()
    |> Multi.insert(
      :attempt,
      RipAttempt.creation_changeset(%RipAttempt{}, %{
        rip_id: rip.id,
        attempt_number: attempt_number,
        cycle_number: rip.cycle_number,
        status: :preparing,
        output_directory: output_directory
      })
    )
    |> Multi.update(
      :rip,
      Rip.lifecycle_changeset(rip, %{
        status: :ripping,
        current_attempt: attempt_number,
        current_progress_percent: nil,
        overall_progress_percent: nil,
        current_task: nil,
        overall_task: nil,
        output_path: output_directory,
        last_progress_at: nil,
        waiting_for_disc_since: nil,
        error_message: nil,
        skip_disc_validation: false,
        started_at: rip.started_at || now,
        finished_at: nil
      })
    )
    |> Repo.transaction()
    |> attempt_creation_result()
  end

  defp attempt_creation_result({:ok, %{attempt: attempt, rip: updated_rip}}),
    do: {:ok, attempt, updated_rip}

  defp attempt_creation_result({:error, _operation, reason, _changes}), do: {:error, reason}

  defp add_runtime_seconds(attempt, attrs) do
    finished_at = Map.get(attrs, :finished_at)

    if (is_nil(Map.get(attrs, :runtime_seconds)) and attempt.started_at) && finished_at do
      Map.put(attrs, :runtime_seconds, runtime_seconds(attempt.started_at, finished_at))
    else
      attrs
    end
  end

  defp complete_attempt_for_rip(rip, attempt_id, attrs, now) do
    case Repo.get_by(RipAttempt, id: attempt_id, rip_id: rip.id) do
      nil -> {:error, :attempt_not_found}
      attempt -> complete_attempt_record(rip, attempt, attrs, now)
    end
  end

  defp complete_attempt_record(rip, attempt, attrs, now) do
    if attempt.status in [:preparing, :ripping, :validating_output, :failed, :interrupted] do
      complete_attempt_records(rip, attempt, attrs, now)
    else
      {:error, :attempt_terminal}
    end
  end

  defp complete_attempt_records(rip, attempt, attrs, now) do
    with {:ok, completed_attempt} <-
           Repo.update(
             RipAttempt.completion_changeset(attempt, %{
               status: :completed,
               finished_at: now,
               runtime_seconds: runtime_seconds(attempt.started_at, now),
               exit_code: 0,
               validation_result: :valid,
               error_message: nil
             })
           ),
         {:ok, completed_rip} <- Repo.update(completed_rip_changeset(rip, attempt, attrs)) do
      {:ok, completed_attempt, completed_rip}
    end
  end

  defp completed_rip_changeset(rip, attempt, attrs) do
    Rip.lifecycle_changeset(
      rip,
      terminal_attrs(rip, :completed, nil)
      |> Map.merge(Map.take(attrs, [:encoding, :bit_depth, :hdr, :resolution, :file_path]))
      |> Map.merge(%{
        output_path: attempt.output_directory,
        current_progress_percent: nil,
        overall_progress_percent: nil,
        current_task: nil,
        overall_task: nil,
        last_progress_at: nil,
        runtime_seconds: total_runtime_seconds(rip.id)
      })
    )
  end

  defp throttled_progress_attrs(rip, attrs, now) do
    changed_attrs = changed_progress_attrs(rip, attrs)
    task_changed? = progress_field_changed?(rip, attrs, [:current_task, :overall_task])

    numeric_changed? =
      progress_field_changed?(rip, attrs, [:current_progress_percent, :overall_progress_percent])

    cond do
      task_changed? ->
        Map.put(changed_attrs, :last_progress_at, now)

      numeric_changed? and progress_interval_elapsed?(rip, now) ->
        Map.put(changed_attrs, :last_progress_at, now)

      true ->
        Map.drop(changed_attrs, [:current_progress_percent, :overall_progress_percent])
    end
  end

  defp changed_progress_attrs(rip, attrs) do
    Enum.reduce(attrs, %{}, fn {field, value}, changed ->
      if Map.get(rip, field) != value, do: Map.put(changed, field, value), else: changed
    end)
  end

  defp progress_field_changed?(rip, attrs, fields) do
    Enum.any?(fields, &(Map.has_key?(attrs, &1) and Map.get(rip, &1) != Map.get(attrs, &1)))
  end

  defp progress_interval_elapsed?(%{last_progress_at: nil}, _now), do: true

  defp progress_interval_elapsed?(%{last_progress_at: last_progress_at}, now) do
    DateTime.diff(now, last_progress_at, :second) >= @progress_interval_seconds
  end

  defp update_attempt_record(rip, attempt, attrs) do
    if attempt.status in [:completed, :failed, :cancelled, :interrupted] and
         attrs[:status] != attempt.status do
      {:error, :attempt_terminal}
    else
      attrs = add_runtime_seconds(attempt, attrs)

      with {:ok, updated_attempt} <-
             Repo.update(RipAttempt.completion_changeset(attempt, attrs)),
           {:ok, updated_rip} <- update_runtime(rip) do
        {:ok, updated_attempt, updated_rip}
      end
    end
  end

  defp rename_completed_output(
         %Rip{
           status: :completed,
           desired_filename: desired_filename,
           file_path: file_path,
           output_path: output_directory
         } = rip
       )
       when is_binary(desired_filename) and is_binary(file_path) and is_binary(output_directory) do
    case Staging.rename_output_file(rip.id, output_directory, file_path, desired_filename) do
      {:ok, ^file_path} ->
        {:ok, rip}

      {:ok, renamed_file_path} ->
        Repo.update(Rip.lifecycle_changeset(rip, %{file_path: renamed_file_path}))

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp rename_completed_output(%Rip{status: :completed, desired_filename: filename})
       when is_binary(filename),
       do: {:error, :file_not_found}

  defp rename_completed_output(%Rip{} = rip), do: {:ok, rip}

  defp locked_rip(rip_id) do
    Rip
    |> where([rip], rip.id == ^rip_id)
    |> lock("FOR UPDATE")
    |> Repo.one()
  end

  defp transaction_result(nil, _fun), do: Repo.rollback(:not_found)

  defp transaction_result(rip, fun), do: normalize_transaction_result(fun.(rip), rip)

  defp normalize_transaction_result({:ok, attempt, %Rip{} = updated_rip}, _rip),
    do: %{attempt: attempt, rip: updated_rip}

  defp normalize_transaction_result({:ok, %Rip{} = updated_rip}, _rip), do: %{rip: updated_rip}

  defp normalize_transaction_result({:ok, value}, rip), do: %{rip: rip, result: value}

  defp normalize_transaction_result({:error, reason}, _rip), do: Repo.rollback(reason)

  defp broadcast_result({:ok, %{rip: %Rip{} = rip} = values}) do
    Media.broadcast_rip({:updated, rip})
    {:ok, values}
  end

  defp broadcast_result({:error, reason}), do: {:error, reason}

  defp unwrap_rip({:ok, %{rip: rip}}), do: {:ok, rip}
  defp unwrap_rip(error), do: error

  defp unwrap_result({:ok, %{result: result}}), do: {:ok, result}
  defp unwrap_result({:ok, %{attempt: attempt}}), do: {:ok, attempt}
  defp unwrap_result(error), do: error

  defp calculate_next_attempt_number(rip_id) do
    RipAttempt
    |> where([attempt], attempt.rip_id == ^rip_id)
    |> select([attempt], coalesce(max(attempt.attempt_number), 0))
    |> Repo.one()
    |> Kernel.+(1)
  end

  defp terminal_attrs(rip, status, error_message) do
    now = DateTime.utc_now(:second)

    %{
      status: status,
      error_message: error_message,
      finished_at: now,
      runtime_seconds: total_runtime_seconds(rip.id),
      waiting_for_disc_since: nil,
      active_job_id: nil
    }
  end

  defp total_runtime_seconds(rip_id) do
    RipAttempt
    |> where([attempt], attempt.rip_id == ^rip_id)
    |> select([attempt], coalesce(sum(attempt.runtime_seconds), 0))
    |> Repo.one()
  end

  defp waiting_task(:disc_missing), do: "Waiting for expected disc: no disc detected"
  defp waiting_task(:disc_mismatch), do: "Waiting for expected disc: different disc detected"
  defp waiting_task(_reason), do: "Waiting for expected disc"

  defp update_runtime(rip) do
    Repo.update(Rip.lifecycle_changeset(rip, %{runtime_seconds: total_runtime_seconds(rip.id)}))
  end

  defp runtime_seconds(nil, _finished_at), do: nil

  defp runtime_seconds(started_at, finished_at),
    do: max(DateTime.diff(finished_at, started_at, :second), 0)
end
