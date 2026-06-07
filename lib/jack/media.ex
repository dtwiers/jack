defmodule Jack.Media do
  @moduledoc """
  The Media context.
  """

  import Ecto.Query, warn: false
  alias Jack.Repo

  alias Jack.Accounts.Scope
  alias Jack.Media.{Rip, RipInspector}

  @doc """
  Subscribes to scoped notifications about any rip changes.

  The broadcasted messages match the pattern:

    * {:created, %Rip{}}
    * {:updated, %Rip{}}
    * {:deleted, %Rip{}}

  """
  def subscribe_rips(%Scope{} = scope) do
    key = scope.user.id

    Phoenix.PubSub.subscribe(Jack.PubSub, "user:#{key}:rips")
  end

  defp broadcast_rip(%Scope{} = scope, message) do
    key = scope.user.id

    Phoenix.PubSub.broadcast(Jack.PubSub, "user:#{key}:rips", message)
  end

  @doc """
  Returns the list of rips.

  ## Examples

      iex> list_rips(scope)
      [%Rip{}, ...]

  """
  def list_rips(%Scope{} = scope) do
    Rip
    |> where([rip], rip.user_id == ^scope.user.id)
    |> order_by([rip], desc: rip.inserted_at, desc: rip.id)
    |> Repo.all()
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
  def get_rip!(%Scope{} = scope, id) do
    Repo.get_by!(Rip, id: id, user_id: scope.user.id)
  end

  @doc """
  Creates a rip.

  ## Examples

      iex> create_rip(scope, %{field: value})
      {:ok, %Rip{}}

      iex> create_rip(scope, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def create_rip(%Scope{} = scope, attrs) do
    with {:ok, rip = %Rip{}} <-
           %Rip{}
           |> Rip.changeset(attrs, scope)
           |> Repo.insert() do
      broadcast_rip(scope, {:created, rip})
      {:ok, rip}
    end
  end

  def create_rips_for_titles(%Scope{} = scope, attrs_list) when is_list(attrs_list) do
    Repo.transaction(fn ->
      Enum.map(attrs_list, fn attrs ->
        scope
        |> create_rip(attrs)
        |> unwrap_rip_result()
      end)
    end)
  end

  @doc """
  Updates a rip.

  ## Examples

      iex> update_rip(scope, rip, %{field: new_value})
      {:ok, %Rip{}}

      iex> update_rip(scope, rip, %{field: bad_value})
      {:error, %Ecto.Changeset{}}

  """
  def update_rip(%Scope{} = scope, %Rip{} = rip, attrs) do
    true = rip.user_id == scope.user.id

    with {:ok, rip = %Rip{}} <-
           rip
           |> Rip.changeset(attrs, scope)
           |> Repo.update() do
      broadcast_rip(scope, {:updated, rip})
      {:ok, rip}
    end
  end

  @doc """
  Locks a rip's identity by source, source_id, and media_kind.

  ## Examples

      iex> lock_rip_identity(scope, rip, %{source: :imdb, source_id: "tt1234567", media_kind: :movie, metadata: %{}})
      {:ok, %Rip{}}

  """
  def lock_rip_identity(%Scope{} = scope, %Rip{} = rip, attrs) do
    true = rip.user_id == scope.user.id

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
      broadcast_rip(scope, {:updated, rip})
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
  def delete_rip(%Scope{} = scope, %Rip{} = rip) do
    true = rip.user_id == scope.user.id

    with {:ok, rip = %Rip{}} <-
           Repo.delete(rip) do
      broadcast_rip(scope, {:deleted, rip})
      {:ok, rip}
    end
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking rip changes.

  ## Examples

      iex> change_rip(scope, rip)
      %Ecto.Changeset{data: %Rip{}}

  """
  def change_rip(%Scope{} = scope, %Rip{} = rip, attrs \\ %{}) do
    true = rip.user_id == scope.user.id

    Rip.changeset(rip, attrs, scope)
  end

  @doc """
  Creates a pending rip from a disc scan title struct.

  Builds attrs from the disc name, drive index, and Ripper `Title` struct,
  falling back to a timestamp-based path when no `output_filename` is present.
  """
  def create_rip_from_disc_title(%Scope{} = scope, disc_name, drive_index, title) do
    output_path = title.output_filename || default_rip_output_path(disc_name, title.index)

    create_rip(scope, %{
      disc_name: disc_name,
      title_name: title.name,
      title_index: title.index,
      drive_index: drive_index,
      output_path: output_path,
      status: :pending,
      titles: %{}
    })
  end

  defp default_rip_output_path(disc_name, title_index) do
    now = DateTime.utc_now()
    date_part = Date.to_string(now)
    time_part = Time.to_string(now) |> String.slice(0, 8) |> String.replace(":", "-")
    "#{date_part}_#{time_part}_#{disc_name}_title_#{title_index}"
  end

  @doc """
  Updates the status of a rip by ID.
  Used by RipManager to update status during rip process.
  """
  def update_rip_status(rip_id, status, error_message \\ nil) do
    case Repo.get(Rip, rip_id) do
      nil ->
        {:error, :not_found}

      rip ->
        attrs = status_update_attrs(rip, status, error_message)
        rip |> Ecto.Changeset.change(attrs) |> Repo.update()
    end
  end

  @doc """
  Updates rip metadata after a successful rip finishes.
  """
  def update_rip_media_details(rip_id, attrs) when is_map(attrs) do
    case Repo.get(Rip, rip_id) do
      nil ->
        {:error, :not_found}

      rip ->
        rip
        |> Ecto.Changeset.change(
          Map.take(attrs, [:encoding, :bit_depth, :hdr, :resolution, :file_path, :title_name])
        )
        |> Repo.update()
    end
  end

  def delete_rip_with_files(%Scope{} = scope, %Rip{} = rip) do
    true = rip.user_id == scope.user.id

    case delete_output_target(rip) do
      :ok -> delete_rip(scope, rip)
      {:error, reason} -> {:error, {:file_delete_failed, reason}}
    end
  end

  def playable_file_path(%Rip{} = rip) do
    cond do
      is_binary(rip.file_path) and File.exists?(rip.file_path) -> {:ok, rip.file_path}
      is_binary(rip.output_path) -> RipInspector.find_playable_file(rip.output_path)
      true -> {:error, :file_not_found}
    end
  end

  defp status_update_attrs(rip, status, error_message) do
    now = DateTime.utc_now(:second)

    base_attrs = %{status: status}

    base_attrs =
      if error_message, do: Map.put(base_attrs, :error_message, error_message), else: base_attrs

    case status do
      :ripping ->
        Map.put_new(base_attrs, :started_at, rip.started_at || now)

      final_status when final_status in [:completed, :failed, :cancelled] ->
        started_at = rip.started_at || now

        base_attrs
        |> Map.put(:started_at, started_at)
        |> Map.put(:finished_at, now)
        |> Map.put(:runtime_seconds, DateTime.diff(now, started_at, :second))

      _ ->
        base_attrs
    end
  end

  @doc """
  Deletes a rip by ID.
  Used by RipManager when user chooses to delete files and DB record.
  """
  def delete_rip(rip_id) do
    case Repo.get(Rip, rip_id) do
      nil -> {:error, :not_found}
      rip -> Repo.delete(rip)
    end
  end

  defp delete_output_target(%Rip{} = rip) do
    cond do
      is_binary(rip.file_path) and File.exists?(rip.file_path) ->
        delete_file_and_maybe_empty_parent(rip.file_path, rip.output_path)

      is_binary(rip.output_path) and File.exists?(rip.output_path) ->
        case File.rm_rf(rip.output_path) do
          {:ok, _paths} -> :ok
          {:error, reason, _path} -> {:error, reason}
        end

      true ->
        :ok
    end
  end

  defp delete_file_and_maybe_empty_parent(file_path, output_path) do
    with :ok <- File.rm(file_path),
         :ok <- maybe_delete_empty_parent(output_path, file_path) do
      :ok
    else
      {:error, reason} -> {:error, reason}
    end
  end

  defp maybe_delete_empty_parent(output_path, file_path) do
    parent = output_path || Path.dirname(file_path)

    if is_binary(parent) and File.dir?(parent) and parent == Path.dirname(file_path) do
      case File.ls(parent) do
        {:ok, []} -> File.rmdir(parent)
        {:ok, _entries} -> :ok
        {:error, reason} -> {:error, reason}
      end
    else
      :ok
    end
  end

  defp unwrap_rip_result({:ok, rip}), do: rip
  defp unwrap_rip_result({:error, changeset}), do: Repo.rollback(changeset)
end
