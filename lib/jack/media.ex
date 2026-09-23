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

    with {:ok, rip = %Rip{}} <-
           rip
           |> Rip.identity_changeset(identity_attrs)
           |> Repo.update() do
      broadcast_rip({:updated, rip})
      {:ok, rip}
    end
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
  def create_rip_from_disc_title(%Scope{} = scope, disc, drive_index, title) do
    create_and_enqueue_rip(scope, disc, drive_index, title)
  end

  def create_and_enqueue_rip(%Scope{user: %{id: user_id}}, disc, drive_index, title) do
    %{disc_snapshot: disc_snapshot, title_snapshot: title_snapshot, fingerprint: fingerprint} =
      RipFingerprint.from_disc_title(disc, title)

    attrs = %{
      disc_name: disc_snapshot["name"] || "Unknown disc",
      title_name: title.name,
      title_index: title.index,
      drive_index: drive_index,
      status: :pending,
      # The title was just scanned on this disc, so the first physical attempt
      # can skip re-validating the fingerprint. Any retry, wait, or recovery
      # clears this flag and validates normally.
      skip_disc_validation: true,
      disc_fingerprint: fingerprint,
      disc_snapshot: disc_snapshot,
      title_snapshot: title_snapshot
    }

    enqueue_rip(attrs, user_id)
  end

  def check_rip_again(%Scope{user: %{id: _id}}, %Rip{} = rip) do
    Repo.transaction(fn ->
      current_rip = lock_rip(rip.id)

      if is_nil(current_rip) or current_rip.status != :waiting_for_disc do
        Repo.rollback(:not_waiting_for_disc)
      end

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
    |> case do
      {:ok, updated_rip} ->
        wake_rip_queue()
        broadcast_rip({:updated, updated_rip})
        {:ok, updated_rip}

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
