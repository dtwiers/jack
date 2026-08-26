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
    if Rip.terminal?(rip.status) do
      with {:ok, rip = %Rip{}} <- Repo.delete(rip) do
        broadcast_rip({:deleted, rip})
        {:ok, rip}
      end
    else
      {:error, :active_rip}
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

  Builds attrs from the disc name, drive index, and Ripper `Title` struct,
  falling back to a timestamp-based path when no `output_filename` is present.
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
      disc_fingerprint: fingerprint,
      disc_snapshot: disc_snapshot,
      title_snapshot: title_snapshot
    }

    enqueue_rip(attrs, user_id)
  end

  def check_rip_again(%Scope{user: %{id: _id}}, %Rip{} = rip) do
    with {:ok, updated_rip} <- Ripping.check_again(rip.id),
         :ok <- make_job_available(updated_rip.active_job_id) do
      {:ok, updated_rip}
    end
  end

  def cancel_rip(%Scope{user: %{id: _id}}, %Rip{} = rip) do
    with {:ok, updated_rip} <- Ripping.request_cancellation(rip.id) do
      if updated_rip.status == :cancelling do
        Jack.MasterStatus.stop_rip(updated_rip.id)
      else
        cancel_job(updated_rip.active_job_id)
      end

      {:ok, updated_rip}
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
            active_job_id: nil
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
    attrs = %{
      disc_name: rip.disc_name,
      title_name: rip.title_name,
      title_index: rip.title_index,
      drive_index: rip.drive_index,
      status: :pending,
      disc_fingerprint: rip.disc_fingerprint,
      disc_snapshot: rip.disc_snapshot,
      title_snapshot: rip.title_snapshot,
      identity_source: rip.identity_source,
      identity_source_id: rip.identity_source_id,
      identity_media_kind: rip.identity_media_kind,
      identity_metadata: rip.identity_metadata,
      identity_locked_at: if(rip.identity_source, do: DateTime.utc_now(:second))
    }

    enqueue_rip(attrs, user_id)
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

  def delete_rip_with_files(%Scope{user: %{id: _id}} = scope, %Rip{} = rip) do
    if Rip.terminal?(rip.status) do
      case Staging.delete_rip_tree(rip.id) do
        :ok -> delete_rip(scope, rip)
        {:error, reason} -> {:error, {:file_delete_failed, reason}}
      end
    else
      {:error, :active_rip}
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

  defp make_job_available(nil), do: {:error, :job_not_found}

  defp make_job_available(job_id) do
    {count, _} =
      Oban.Job
      |> where([job], job.id == ^job_id)
      |> Repo.update_all(set: [state: "available", scheduled_at: DateTime.utc_now(:second)])

    if count == 1, do: :ok, else: {:error, :job_not_found}
  end

  defp cancel_job(nil), do: :ok

  defp cancel_job(job_id) do
    Oban.Job
    |> where([job], job.id == ^job_id and job.state in ["available", "scheduled", "retryable"])
    |> Repo.update_all(set: [state: "cancelled", cancelled_at: DateTime.utc_now(:second)])

    :ok
  end
end
