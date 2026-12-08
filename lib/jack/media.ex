defmodule Jack.Media do
  @moduledoc """
  The Media context.
  """

  import Ecto.Query, warn: false
  alias Jack.Repo

  alias Ecto.Multi
  alias Jack.Accounts.Scope
  alias Jack.Media.{Rip, RipFingerprint, Ripping}
  alias Jack.Ripper.RipWorker
  alias Jack.Ripper.Staging
  alias Jack.Ripper.State.{Disc, Title}

  @rip_topic "rips"

  @doc """
  Subscribes an authenticated user to household-global Rip notifications.

  The broadcasted messages match the pattern:

    * {:created, %Rip{}}
    * {:updated, %Rip{}}
    * {:deleted, %Rip{}}

  """
  def subscribe_rips(%Scope{user: %{id: _id}}) do
    Phoenix.PubSub.subscribe(Jack.PubSub, @rip_topic)
  end

  def broadcast_rip(message) do
    Phoenix.PubSub.broadcast(Jack.PubSub, @rip_topic, message)
  end

  @doc """
  Returns the list of rips.

  ## Examples

      iex> list_rips(scope)
      [%Rip{}, ...]

  """
  def list_rips(%Scope{user: %{id: _id}}) do
    Rip
    |> order_by([rip], desc: rip.inserted_at, desc: rip.id)
    |> Repo.all()
  end

  @doc """
  Returns every Rip ordered as the flat Oban-backed work queue followed by history.

  Queue positions are derived on each read and are never persisted.
  """
  def list_rips_for_queue(%Scope{user: %{id: _id}}) do
    Rip
    |> join(:left, [rip], job in Oban.Job,
      on:
        job.id == rip.active_job_id and job.queue == "rip" and
          job.state in ["executing", "available", "scheduled", "retryable"] and
          rip.status not in [:completed, :failed, :cancelled]
    )
    |> order_by([rip, job],
      asc:
        fragment(
          "CASE WHEN ? = 'executing' THEN 0 WHEN ? = 'available' THEN 1 WHEN ? IN ('scheduled', 'retryable') THEN 2 WHEN ? IS NULL AND ? NOT IN ('completed', 'failed', 'cancelled') THEN 3 ELSE 4 END",
          job.state,
          job.state,
          job.state,
          job.id,
          rip.status
        ),
      asc: fragment("CASE WHEN ? = 'executing' THEN ? END", job.state, job.id),
      asc: fragment("CASE WHEN ? = 'available' THEN ? END", job.state, job.priority),
      asc: fragment("CASE WHEN ? = 'available' THEN ? END", job.state, job.scheduled_at),
      asc: fragment("CASE WHEN ? = 'available' THEN ? END", job.state, job.id),
      asc:
        fragment(
          "CASE WHEN ? IN ('scheduled', 'retryable') THEN ? END",
          job.state,
          job.scheduled_at
        ),
      asc:
        fragment(
          "CASE WHEN ? IN ('scheduled', 'retryable') THEN ? END",
          job.state,
          job.priority
        ),
      asc: fragment("CASE WHEN ? IN ('scheduled', 'retryable') THEN ? END", job.state, job.id),
      desc_nulls_last:
        fragment(
          "CASE WHEN ? IN ('completed', 'failed', 'cancelled') THEN ? END",
          rip.status,
          rip.finished_at
        ),
      desc:
        fragment(
          "CASE WHEN ? IN ('completed', 'failed', 'cancelled') THEN ? END",
          rip.status,
          rip.inserted_at
        ),
      desc:
        fragment(
          "CASE WHEN ? IN ('completed', 'failed', 'cancelled') THEN ? END",
          rip.status,
          rip.id
        ),
      desc:
        fragment(
          "CASE WHEN ? IS NULL AND ? NOT IN ('completed', 'failed', 'cancelled') THEN ? END",
          job.id,
          rip.status,
          rip.inserted_at
        ),
      desc:
        fragment(
          "CASE WHEN ? IS NULL AND ? NOT IN ('completed', 'failed', 'cancelled') THEN ? END",
          job.id,
          rip.status,
          rip.id
        )
    )
    |> select([rip, job], {rip, job})
    |> Repo.all()
    |> add_queue_labels()
  end

  defp add_queue_labels(rows) do
    rows
    |> Enum.map_reduce(0, &add_queue_label/2)
    |> elem(0)
  end

  defp add_queue_label({rip, %Oban.Job{state: "executing"} = job}, position) do
    {%{rip: rip, job: job, queue_label: "Running"}, position}
  end

  defp add_queue_label(
         {rip, %Oban.Job{state: state} = job},
         position
       )
       when state in ["available", "scheduled", "retryable"] do
    position = position + 1
    label = if position == 1, do: "Next", else: "Queued ##{position}"
    {%{rip: rip, job: job, queue_label: label}, position}
  end

  defp add_queue_label({rip, job}, position) do
    {%{rip: rip, job: job, queue_label: nil}, position}
  end

  def list_submission_rips(%Scope{user: %{id: _id}}, submission_id) do
    case Ecto.UUID.cast(submission_id) do
      {:ok, submission_id} ->
        Rip
        |> where([rip], not is_nil(rip.submission_id) and rip.submission_id == ^submission_id)
        |> order_by([rip], asc: rip.title_index, asc: rip.id)
        |> Repo.all()

      :error ->
        []
    end
  end

  @doc """
  Gets a single rip or returns `nil` when it does not exist.
  """
  def get_rip(%Scope{user: %{id: _id}}, id) do
    case Ecto.Type.cast(:id, id) do
      {:ok, id} -> Repo.get(Rip, id)
      :error -> nil
    end
  end

  @doc """
  Gets a single rip.

  Raises `Ecto.NoResultsError` if the Rip does not exist.

  ## Examples

      iex> get_rip!(scope, 123)
      %Rip{}

      iex> get_rip!(scope, 456)
      ** (Ecto.NoResultsError)

  """
  def get_rip!(%Scope{user: %{id: _id}}, id) do
    Repo.get!(Rip, id)
  end

  @doc """
  Gets a Rip by id without scope authorization.

  For callers that have already authenticated by another mechanism, such as
  a signed stream token.
  """
  def get_rip_by_id(id) do
    case Ecto.Type.cast(:id, id) do
      {:ok, id} -> Repo.get(Rip, id)
      :error -> nil
    end
  end

  @doc """
  Creates a rip.

  ## Examples

      iex> create_rip(scope, %{field: value})
      {:ok, %Rip{}}

      iex> create_rip(scope, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_rip(%Scope{user: %{id: user_id}}, attrs) do
    with {:ok, rip = %Rip{}} <-
           %Rip{}
           |> Rip.creation_changeset(attrs, user_id)
           |> Repo.insert() do
      broadcast_rip({:created, rip})
      {:ok, rip}
    end
  end

  @doc """
  Updates a rip.

  ## Examples

      iex> update_rip(scope, rip, %{field: new_value})
      {:ok, %Rip{}}

      iex> update_rip(scope, rip, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_rip(%Scope{user: %{id: _id}}, %Rip{}, _attrs), do: {:error, :unsupported}

  @doc """
  Locks a rip's identity by source, source_id, and media_kind.

  ## Examples

      iex> lock_rip_identity(scope, rip, %{source: :imdb, source_id: "tt1234567", media_kind: :movie, metadata: %{}})
      {:ok, %Rip{}}

  """
  def lock_rip_identity(%Scope{user: %{id: _id}}, %Rip{} = rip, attrs) do
    identity_attrs = %{
      identity_source: attrs.source,
      identity_source_id: attrs.source_id,
      identity_media_kind: attrs.media_kind,
      identity_metadata: attrs.metadata || %{},
      identity_locked_at: DateTime.utc_now(:second)
    }

    with {:ok, updated_rip} <-
           rip
           |> Rip.identity_changeset(identity_attrs)
           |> Repo.update() do
      finish_identity_lock(updated_rip)
    end
  end

  defp finish_identity_lock(%Rip{} = rip), do: finish_desired_filename_update(rip)

  def set_desired_filename(%Scope{user: %{id: _id}}, %Rip{} = rip, desired_filename) do
    desired_filename =
      if is_binary(rip.desired_filename) and
           (is_nil(desired_filename) or
              (is_binary(desired_filename) and String.trim(desired_filename) == "")) do
        rip.desired_filename
      else
        desired_filename
      end

    with {:ok, updated_rip} <-
           rip
           |> Rip.desired_filename_changeset(%{desired_filename: desired_filename})
           |> Repo.update() do
      finish_desired_filename_update(updated_rip)
    end
  end

  defp finish_desired_filename_update(%Rip{status: :completed} = rip) do
    case Ripping.apply_desired_filename(rip.id) do
      {:ok, updated_rip} ->
        broadcast_rip({:updated, updated_rip})
        {:ok, updated_rip}

      {:error, reason} ->
        broadcast_rip({:updated, rip})
        {:error, {:desired_filename_failed, reason}}
    end
  end

  defp finish_desired_filename_update(%Rip{} = rip) do
    broadcast_rip({:updated, rip})
    {:ok, rip}
  end

  @doc """
  Deletes a rip.

  ## Examples

      iex> delete_rip(scope, rip)
      {:ok, %Rip{}}

      iex> delete_rip(scope, rip)
      {:error, %Ecto.Changeset{}}

  """
  def delete_rip(%Scope{user: %{id: _id}}, %Rip{} = rip) do
    case Repo.transaction(fn -> delete_current_rip(rip.id) end) do
      {:ok, deleted_rip} ->
        broadcast_rip({:deleted, deleted_rip})
        {:ok, deleted_rip}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking rip changes.

  ## Examples

      iex> change_rip(scope, rip)
      %Ecto.Changeset{data: %Rip{}}

  """
  def change_rip(%Scope{user: %{id: _id}}, %Rip{} = rip, attrs \\ %{}) do
    Rip.lifecycle_changeset(rip, attrs)
  end

  @doc """
  Creates a pending rip from a disc scan title struct.

  Builds durable disc and title snapshots from the scanned Ripper structs and
  queues one independent Oban job for the selected title.
  """

  def create_and_enqueue_rip(%Scope{user: %{id: user_id}}, disc, drive_index, title) do
    %{disc_snapshot: disc_snapshot, title_snapshot: title_snapshot, fingerprint: fingerprint} =
      RipFingerprint.from_disc_title(disc, title)

    attrs = %{
      disc_name: disc_snapshot["name"] || "Unknown disc",
      title_name: title.name,
      title_index: title.index,
      drive_index: drive_index,
      status: :pending,
      # A fresh scan authorizes the first physical attempt without a second validation.
      skip_disc_validation: true,
      disc_fingerprint: fingerprint,
      disc_snapshot: disc_snapshot,
      title_snapshot: title_snapshot
    }

    enqueue_rip(attrs, user_id)
  end

  def rip_conflicts_for_disc(%Scope{user: %{id: _id}}, %Disc{} = disc) do
    pairs =
      disc.titles
      |> Enum.flat_map(fn
        {index, %Title{index: index} = title} when is_integer(index) and index >= 0 ->
          [%{index: index, fingerprint: RipFingerprint.from_disc_title(disc, title).fingerprint}]

        _ ->
          []
      end)

    conflicts_for_pairs(pairs)
  end

  def create_rip_submission(%Scope{user: %{id: user_id}}, %Disc{} = disc, drive_index, indexes)
      when is_list(indexes) do
    case submission_titles(disc, indexes) do
      {:ok, titles} -> build_rip_submission(disc, drive_index, titles, user_id)
      {:error, reason} -> {:error, reason}
    end
  end

  def create_rip_submission(%Scope{user: %{id: _id}}, %Disc{}, _drive_index, _indexes),
    do: {:error, :invalid_selection}

  defp build_rip_submission(disc, drive_index, titles, user_id) do
    submission_id = Ecto.UUID.generate()
    prepared = prepare_submission_titles(disc, drive_index, titles)

    multi =
      Multi.new()
      |> Multi.run(:submission_locks, fn repo, _changes ->
        Enum.each(prepared, fn %{index: index, fingerprint_data: data} ->
          repo.query!("SELECT pg_advisory_xact_lock(hashtext($1), $2)", [data.fingerprint, index])
        end)

        {:ok, :locked}
      end)
      |> Multi.run(:existing_rip, fn _repo, _changes -> submission_conflict(prepared) end)
      |> add_submission_items(prepared, submission_id, user_id)

    Repo.transaction(multi) |> finish_submission(prepared)
  end

  defp prepare_submission_titles(disc, drive_index, titles) do
    Enum.map(titles, fn {index, title} ->
      fingerprint_data = RipFingerprint.from_disc_title(disc, title)

      %{
        index: index,
        fingerprint_data: fingerprint_data,
        attrs: %{
          disc_name: fingerprint_data.disc_snapshot["name"] || "Unknown disc",
          title_name: title.name,
          title_index: index,
          drive_index: drive_index,
          status: :pending,
          skip_disc_validation: true,
          disc_fingerprint: fingerprint_data.fingerprint,
          disc_snapshot: fingerprint_data.disc_snapshot,
          title_snapshot: fingerprint_data.title_snapshot
        }
      }
    end)
  end

  defp submission_conflict(prepared) do
    conflicts =
      Enum.map(prepared, fn item ->
        %{index: item.index, fingerprint: item.fingerprint_data.fingerprint}
      end)
      |> conflicts_for_pairs()

    case conflicts do
      conflicts when map_size(conflicts) == 0 ->
        {:ok, :clear}

      conflicts ->
        {_index, rip} = Enum.min_by(conflicts, &elem(&1, 0))
        {:error, {:existing_rip, rip}}
    end
  end

  defp finish_submission({:ok, changes}, prepared) do
    rips = Enum.map(prepared, &Map.fetch!(changes, {:rip_with_job, &1.index}))
    broadcast_rip({:created, rips})
    {:ok, rips}
  end

  defp finish_submission({:error, :existing_rip, {:existing_rip, rip}, _changes}, _prepared),
    do: {:error, {:existing_rip, rip}}

  defp finish_submission({:error, _operation, reason, _changes}, _prepared),
    do: {:error, reason}

  defp submission_titles(%Disc{titles: title_map}, indexes) do
    if valid_selection_indexes?(indexes) do
      resolve_submission_titles(title_map, indexes)
    else
      {:error, :invalid_selection}
    end
  end

  defp valid_selection_indexes?([_index | _rest] = indexes) do
    Enum.all?(indexes, &(is_integer(&1) and &1 >= 0))
  end

  defp valid_selection_indexes?(_indexes), do: false

  defp resolve_submission_titles(title_map, indexes) do
    titles =
      indexes
      |> Enum.uniq()
      |> Enum.sort()
      |> Enum.map(&submission_title(title_map, &1))

    if Enum.all?(titles, & &1), do: {:ok, titles}, else: {:error, :invalid_selection}
  end

  defp submission_title(title_map, index) do
    case Map.get(title_map, index) do
      %Title{index: ^index} = title -> {index, title}
      _ -> nil
    end
  end

  defp add_submission_items(multi, prepared, submission_id, user_id) do
    Enum.reduce(prepared, multi, fn %{index: index, attrs: attrs}, multi ->
      rip_key = {:rip, index}
      job_key = {:job, index}
      rip_with_job_key = {:rip_with_job, index}

      changeset =
        Rip.creation_changeset(%Rip{}, attrs, user_id)
        |> Ecto.Changeset.put_change(:submission_id, submission_id)

      multi
      |> Multi.insert(rip_key, changeset)
      |> Multi.run(job_key, fn _repo, %{^rip_key => rip} ->
        Oban.insert(RipWorker.new(%{rip_id: rip.id}))
      end)
      |> Multi.update(rip_with_job_key, fn %{^rip_key => rip, ^job_key => job} ->
        Rip.lifecycle_changeset(rip, %{active_job_id: job.id})
      end)
    end)
  end

  defp conflicts_for_pairs([]), do: %{}

  defp conflicts_for_pairs(pairs) do
    matching =
      Enum.reduce(pairs, dynamic(false), fn %{index: index, fingerprint: fingerprint},
                                            expression ->
        dynamic(
          [rip],
          ^expression or (rip.title_index == ^index and rip.disc_fingerprint == ^fingerprint)
        )
      end)

    Rip
    |> where(^matching)
    |> order_by([rip], desc: rip.inserted_at, desc: rip.id)
    |> Repo.all()
    |> Enum.reduce(%{}, &prefer_rip_conflict/2)
  end

  defp prefer_rip_conflict(rip, conflicts) do
    case Map.get(conflicts, rip.title_index) do
      nil ->
        Map.put(conflicts, rip.title_index, rip)

      existing ->
        if Rip.terminal?(existing.status) and not Rip.terminal?(rip.status) do
          Map.put(conflicts, rip.title_index, rip)
        else
          conflicts
        end
    end
  end

  def check_rip_again(%Scope{user: %{id: _id}}, %Rip{} = rip) do
    fingerprint = rip.disc_fingerprint

    Repo.transaction(fn ->
      waiting_rips =
        Rip
        |> where(
          [candidate],
          candidate.disc_fingerprint == ^fingerprint and candidate.status == :waiting_for_disc
        )
        |> order_by([candidate], asc: candidate.id)
        |> lock("FOR UPDATE")
        |> Repo.all()

      unless Enum.any?(waiting_rips, &(&1.id == rip.id)) do
        Repo.rollback(:not_waiting_for_disc)
      end

      Enum.map(waiting_rips, fn current_rip ->
        updated_rip =
          Repo.update!(
            Rip.lifecycle_changeset(current_rip, %{
              status: :pending,
              current_task: "Checking for expected disc",
              skip_disc_validation: false
            })
          )

        ensure_active_job(updated_rip)
      end)
    end)
    |> case do
      {:ok, updated_rips} ->
        wake_rip_queue()
        Enum.each(updated_rips, &broadcast_rip({:updated, &1}))
        {:ok, Enum.find(updated_rips, &(&1.id == rip.id))}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def start_rip(%Scope{user: %{id: _id}}, %Rip{} = rip) do
    result =
      Repo.transaction(fn ->
        current_rip = lock_rip(rip.id)

        if is_nil(current_rip) or current_rip.status != :pending do
          Repo.rollback(:not_startable)
        end

        ensure_active_job(current_rip)
      end)

    case result do
      {:ok, started_rip} ->
        wake_rip_queue()
        broadcast_rip({:updated, started_rip})
        {:ok, started_rip}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def cancel_rip(%Scope{user: %{id: _id}}, %Rip{} = rip) do
    active_job_id = rip.active_job_id

    with {:ok, updated_rip} <- Ripping.request_cancellation(rip.id) do
      if updated_rip.status == :cancelling do
        cancel_running_rip(updated_rip)
      else
        cancel_job(active_job_id)
        {:ok, updated_rip}
      end
    end
  end

  def cancel_submission_remaining(%Scope{user: %{id: _id}} = scope, submission_id) do
    case Ecto.UUID.cast(submission_id) do
      {:ok, submission_id} -> cancel_submission_by_id(scope, submission_id)
      :error -> {:error, :invalid_submission_id}
    end
  end

  defp cancel_submission_by_id(scope, submission_id) do
    case cancel_submission_rips(list_submission_rips(scope, submission_id), %{
           cancelled: [],
           untouched: []
         }) do
      {:ok, %{cancelled: cancelled, untouched: untouched}} ->
        {:ok, %{cancelled: Enum.reverse(cancelled), untouched: Enum.reverse(untouched)}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp cancel_submission_rips([], result), do: {:ok, result}

  defp cancel_submission_rips([rip | rest], result) do
    case cancel_submission_member(rip.id) do
      {:cancelled, cancelled_rip} ->
        cancel_submission_rips(rest, %{result | cancelled: [cancelled_rip | result.cancelled]})

      {:untouched, nil} ->
        cancel_submission_rips(rest, result)

      {:untouched, untouched_rip} ->
        cancel_submission_rips(rest, %{result | untouched: [untouched_rip | result.untouched]})

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp cancel_submission_member(rip_id) when is_integer(rip_id) do
    case Repo.get(Rip, rip_id) do
      %Rip{} = rip -> cancel_submission_member(rip)
      nil -> {:untouched, nil}
    end
  end

  defp cancel_submission_member(%Rip{} = rip) do
    if Ripping.queued_cancellable?(rip.status) do
      cancel_queued_submission_member(rip)
    else
      {:untouched, rip}
    end
  end

  defp cancel_queued_submission_member(rip) do
    active_job_id = rip.active_job_id

    case Ripping.cancel_queued_rip(rip.id) do
      {:ok, cancelled_rip} ->
        cancel_job(active_job_id)
        {:cancelled, cancelled_rip}

      {:error, reason} when reason in [:not_cancellable, :not_found] ->
        {:untouched, Repo.get(Rip, rip.id)}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp cancel_without_active_operation(rip) do
    case Ripping.cancel(rip.id) do
      {:ok, cancelled_rip} -> {:ok, cancelled_rip}
      {:error, _reason} -> {:ok, rip}
    end
  end

  defp cancel_running_rip(rip) do
    Jack.MasterStatus.stop_rip(rip.id)

    if Jack.MasterStatus.rip_operation_active?(rip.id) do
      {:ok, rip}
    else
      cancel_without_active_operation(rip)
    end
  end

  def retry_rip(%Scope{user: %{id: _id}}, %Rip{} = rip) do
    Repo.transaction(fn ->
      rip =
        Rip
        |> where([rip], rip.id == ^rip.id)
        |> lock("FOR UPDATE")
        |> Repo.one!()

      if rip.status not in [:failed, :cancelled] do
        Repo.rollback(:not_retryable)
      end

      reset_rip =
        Repo.update!(
          Rip.lifecycle_changeset(rip, %{
            status: :pending,
            cycle_number: rip.cycle_number + 1,
            current_attempt: nil,
            error_message: nil,
            finished_at: nil,
            waiting_for_disc_since: nil,
            active_job_id: nil,
            skip_disc_validation: false
          })
        )

      {:ok, job} = Oban.insert(RipWorker.new(%{rip_id: reset_rip.id}))
      Repo.update!(Rip.lifecycle_changeset(reset_rip, %{active_job_id: job.id}))
    end)
    |> case do
      {:ok, updated_rip} ->
        broadcast_rip({:updated, updated_rip})
        {:ok, updated_rip}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def rerip(%Scope{user: %{id: user_id}}, %Rip{status: :completed} = rip) do
    case Repo.get(Rip, rip.id) do
      %Rip{status: :completed} = current_rip ->
        attrs = %{
          disc_name: current_rip.disc_name,
          title_name: current_rip.title_name,
          title_index: current_rip.title_index,
          drive_index: current_rip.drive_index,
          status: :pending,
          disc_fingerprint: current_rip.disc_fingerprint,
          disc_snapshot: current_rip.disc_snapshot,
          title_snapshot: current_rip.title_snapshot
        }

        attrs =
          if current_rip.identity_locked_at do
            Map.merge(attrs, %{
              identity_source: current_rip.identity_source,
              identity_source_id: current_rip.identity_source_id,
              identity_media_kind: current_rip.identity_media_kind,
              identity_metadata: current_rip.identity_metadata,
              identity_locked_at: DateTime.utc_now(:second)
            })
          else
            attrs
          end

        enqueue_rip(attrs, user_id)

      _ ->
        {:error, :not_completed}
    end
  end

  def rerip(%Scope{user: %{id: _id}}, %Rip{}), do: {:error, :not_completed}

  defp enqueue_rip(attrs, user_id) do
    Multi.new()
    |> Multi.insert(:rip, Rip.creation_changeset(%Rip{}, attrs, user_id))
    |> Multi.run(:job, fn _repo, %{rip: rip} -> Oban.insert(RipWorker.new(%{rip_id: rip.id})) end)
    |> Multi.update(:rip_with_job, fn %{rip: rip, job: job} ->
      Rip.lifecycle_changeset(rip, %{active_job_id: job.id})
    end)
    |> Repo.transaction()
    |> case do
      {:ok, %{rip_with_job: rip}} ->
        broadcast_rip({:created, rip})
        {:ok, rip}

      {:error, _operation, reason, _changes} ->
        {:error, reason}
    end
  end

  def delete_rip_with_files(%Scope{user: %{id: _id}}, %Rip{} = rip) do
    case Repo.transaction(fn -> delete_current_rip_with_files(rip.id) end) do
      {:ok, deleted_rip} ->
        broadcast_rip({:deleted, deleted_rip})
        {:ok, deleted_rip}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def playable_file_path(%Rip{status: :completed, file_path: file_path, id: rip_id})
      when is_binary(file_path) do
    case Staging.valid_file?(rip_id, file_path) do
      :ok -> {:ok, file_path}
      {:error, _reason} -> {:error, :file_not_found}
    end
  end

  def playable_file_path(%Rip{}), do: {:error, :file_not_found}

  defp ensure_active_job(%Rip{} = rip) do
    case rip.active_job_id && Repo.get(Oban.Job, rip.active_job_id) do
      %Oban.Job{state: state}
      when state in ["available", "scheduled", "executing", "retryable"] ->
        if state in ["scheduled", "retryable"] do
          make_job_available(rip.active_job_id)
        end

        rip

      _ ->
        {:ok, job} = Oban.insert(RipWorker.new(%{rip_id: rip.id}))
        Repo.update!(Rip.lifecycle_changeset(rip, %{active_job_id: job.id}))
    end
  end

  defp make_job_available(job_id) do
    Oban.Job
    |> where([job], job.id == ^job_id and job.state in ["available", "scheduled", "retryable"])
    |> Repo.update_all(set: [state: "available", scheduled_at: DateTime.utc_now(:second)])

    :ok
  end

  defp wake_rip_queue do
    case Oban.Notifier.notify(Oban, :insert, %{queue: "rip"}) do
      :ok -> :ok
      {:error, _reason} -> :ok
    end
  end

  defp cancel_job(nil), do: :ok

  defp cancel_job(job_id) do
    Oban.Job
    |> where([job], job.id == ^job_id and job.state in ["available", "scheduled", "retryable"])
    |> Repo.update_all(set: [state: "cancelled", cancelled_at: DateTime.utc_now(:second)])

    :ok
  end

  defp lock_rip(rip_id) do
    Rip
    |> where([rip], rip.id == ^rip_id)
    |> lock("FOR UPDATE")
    |> Repo.one()
  end

  defp delete_current_rip(rip_id) do
    rip = terminal_rip_or_rollback(rip_id)
    Repo.delete!(rip)
  end

  defp delete_current_rip_with_files(rip_id) do
    rip = terminal_rip_or_rollback(rip_id)

    case Staging.delete_rip_tree(rip.id) do
      :ok -> Repo.delete!(rip)
      {:error, reason} -> Repo.rollback({:file_delete_failed, reason})
    end
  end

  defp terminal_rip_or_rollback(rip_id) do
    case lock_rip(rip_id) do
      %Rip{} = rip ->
        if Rip.terminal?(rip.status), do: rip, else: Repo.rollback(:active_rip)

      nil ->
        Repo.rollback(:active_rip)
    end
  end
end
