defmodule Jack.Ripper.StartupReconciler do
  @moduledoc false

  import Ecto.Query

  alias Jack.Media.{Rip, RipInspector, Ripping}
  alias Jack.Repo
  alias Jack.Ripper.{RipWorker, Staging}

  @recoverable_statuses [:pending, :validating_disc, :waiting_for_disc, :ripping, :retrying]
  @reconciled_statuses @recoverable_statuses ++ [:cancelling]

  def reconcile do
    Rip
    |> where([rip], rip.status in ^@reconciled_statuses)
    |> select([rip], rip.id)
    |> Repo.all()
    |> Enum.each(&reconcile_rip/1)

    :ok
  end

  defp reconcile_rip(rip_id) do
    rip = Repo.get!(Rip, rip_id)

    case rip.status do
      :cancelling ->
        {:ok, _rip} = Ripping.cancel(rip.id)

      :ripping ->
        reconcile_interrupted_rip(rip)

      :waiting_for_disc ->
        ensure_job(rip, schedule_in: div(recheck_ms(), 1000))

      status when status in [:pending, :validating_disc, :retrying] ->
        requeue_or_fail(rip)
    end
  end

  defp reconcile_interrupted_rip(rip) do
    case List.last(Ripping.list_attempts(rip.id)) do
      nil ->
        requeue_or_fail(rip)

      attempt ->
        case recover_output(rip, attempt) do
          {:ok, metadata} ->
            {:ok, _attempt} =
              Ripping.finish_attempt(rip.id, attempt.id, :completed, nil,
                validation_result: :valid
              )

            {:ok, _rip} = Ripping.complete(rip.id, metadata)

          :error ->
            {:ok, _attempt} = Ripping.finish_attempt(rip.id, attempt.id, :interrupted)
            requeue_or_fail(Repo.get!(Rip, rip.id))
        end
    end
  end

  defp recover_output(rip, attempt) do
    with :ok <- Staging.validate_attempt_directory(rip.id, attempt.output_directory),
         {:ok, metadata} <- RipInspector.inspect_output(attempt.output_directory) do
      {:ok, metadata}
    else
      _ -> :error
    end
  end

  defp requeue_or_fail(rip) do
    if Ripping.attempts_in_cycle(rip.id, rip.cycle_number) < 2 do
      {:ok, requeued_rip} = Ripping.requeue_after_recovery(rip.id)
      ensure_job(requeued_rip)
    else
      {:ok, _rip} = Ripping.fail(rip.id, "Rip interrupted and no attempts remain in this cycle")
    end
  end

  defp ensure_job(%Rip{active_job_id: job_id} = rip, opts \\ []) do
    if active_job?(job_id) do
      :ok
    else
      scheduled_at =
        DateTime.add(DateTime.utc_now(:second), Keyword.get(opts, :schedule_in, 0), :second)

      {:ok, job} =
        Oban.insert(
          RipWorker.new(%{rip_id: rip.id},
            schedule_in: max(DateTime.diff(scheduled_at, DateTime.utc_now(:second), :second), 0)
          )
        )

      {:ok, _rip} = Ripping.set_active_job(rip.id, job.id)
      :ok
    end
  end

  defp active_job?(nil), do: false

  defp active_job?(job_id) do
    Repo.exists?(
      from(job in Oban.Job,
        where:
          job.id == ^job_id and job.state in ["available", "scheduled", "executing", "retryable"]
      )
    )
  end

  defp recheck_ms do
    Application.get_env(:jack, :rip, [])
    |> Keyword.get(:disc_recheck_ms, :timer.minutes(5))
  end
end
