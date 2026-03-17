defmodule Jack.Media do
  @moduledoc """
  The Media context.
  """

  import Ecto.Query, warn: false
  alias Jack.Repo

  alias Jack.Accounts.Scope
  alias Jack.Media.Rip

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
    Repo.all_by(Rip, user_id: scope.user.id)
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
  Updates the status of a rip by ID.
  Used by RipManager to update status during rip process.
  """
  def update_rip_status(rip_id, status, error_message \\ nil) do
    case Repo.get(Rip, rip_id) do
      nil ->
        {:error, :not_found}

      rip ->
        changeset = Ecto.Changeset.change(rip, status: status)

        changeset =
          if error_message,
            do: Ecto.Changeset.change(changeset, error_message: error_message),
            else: changeset

        Repo.update(changeset)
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
end
