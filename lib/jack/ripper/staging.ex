defmodule Jack.Ripper.Staging do
  @moduledoc false

  def root do
    case Application.get_env(:jack, :rip, []) |> Keyword.get(:staging_root) do
      root when is_binary(root) ->
        if Path.type(root) == :absolute, do: {:ok, Path.expand(root)}, else: {:error, :invalid_staging_root}

      _ ->
        {:error, :invalid_staging_root}
    end
  end

  def prepare_attempt(rip_id, attempt_number) when is_integer(rip_id) and is_integer(attempt_number) do
    with {:ok, root} <- root(),
         :ok <- validate_root(root),
         {:ok, path} <- contained_path(root, rip_id, attempt_number),
         :ok <- File.mkdir_p(path),
         :ok <- reject_symlinks(root, path) do
      {:ok, path}
    end
  end

  def rip_root(rip_id) when is_integer(rip_id) do
    with {:ok, root} <- root(), do: contained_path(root, rip_id)
  end

  def valid_file?(rip_id, file_path) when is_integer(rip_id) and is_binary(file_path) do
    with {:ok, staging_root} <- root(),
         :ok <- validate_root(staging_root),
         {:ok, rip_root} <- contained_path(staging_root, rip_id),
         :ok <- ensure_contained(rip_root, file_path),
         :ok <- reject_symlinks(rip_root, file_path),
         {:ok, %File.Stat{type: :regular, size: size}} <- File.lstat(file_path),
         true <- size > 0 do
      :ok
    else
      false -> {:error, :empty_file}
      {:ok, _} -> {:error, :not_regular_file}
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_attempt_directory(rip_id, directory) when is_integer(rip_id) and is_binary(directory) do
    with {:ok, staging_root} <- root(),
         :ok <- validate_root(staging_root),
         {:ok, rip_root} <- contained_path(staging_root, rip_id),
         :ok <- ensure_contained(rip_root, directory),
         :ok <- reject_symlinks(rip_root, directory),
         {:ok, %File.Stat{type: :directory}} <- File.lstat(directory) do
      :ok
    else
      {:ok, _} -> {:error, :invalid_attempt_directory}
      {:error, reason} -> {:error, reason}
    end
  end

  def remove_empty_attempt(directory) when is_binary(directory) do
    case File.ls(directory) do
      {:ok, []} -> File.rmdir(directory)
      {:ok, _entries} -> :ok
      {:error, :enoent} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  def delete_rip_tree(rip_id) when is_integer(rip_id) do
    with {:ok, root} <- root(),
         :ok <- validate_root(root),
         {:ok, rip_root} <- contained_path(root, rip_id),
         :ok <- reject_symlinks(root, rip_root) do
      case File.rm_rf(rip_root) do
        {:ok, _paths} -> :ok
        {:error, reason, _path} -> {:error, reason}
      end
    end
  end

  defp validate_root(root) do
    with {:ok, %File.Stat{type: :directory}} <- File.lstat(root),
         :ok <- reject_symlinks(root, root) do
      :ok
    else
      {:ok, %File.Stat{type: :symlink}} -> {:error, :symlink_not_allowed}
      {:ok, _} -> {:error, :invalid_staging_root}
      {:error, reason} -> {:error, reason}
    end
  end

  defp contained_path(root, rip_id, attempt_number \\ nil) do
    parts = [root, "rip-#{rip_id}"] ++ if(attempt_number, do: ["attempt-#{attempt_number}"], else: [])
    path = Path.join(parts) |> Path.expand()

    case ensure_contained(root, path) do
      :ok -> {:ok, path}
      error -> error
    end
  end

  defp ensure_contained(root, path) do
    root = Path.expand(root)
    path = Path.expand(path)

    if path == root or String.starts_with?(path, root <> "/") do
      :ok
    else
      {:error, :path_escapes_staging_root}
    end
  end

  defp reject_symlinks(root, path) do
    root = Path.expand(root)
    path = Path.expand(path)

    relative = Path.relative_to(path, root)

    if relative == path do
      {:error, :path_escapes_staging_root}
    else
      relative
      |> Path.split()
      |> Enum.reject(&(&1 in [".", "/"]))
      |> Enum.reduce_while({:ok, root}, fn part, {:ok, current} ->
        current = Path.join(current, part)

        case File.lstat(current) do
          {:ok, %File.Stat{type: :symlink}} -> {:halt, {:error, :symlink_not_allowed}}
          {:ok, _stat} -> {:cont, {:ok, current}}
          {:error, :enoent} -> {:cont, {:ok, current}}
          {:error, reason} -> {:halt, {:error, reason}}
        end
      end)
      |> case do
        {:ok, _current} -> :ok
        error -> error
      end
    end
  end
end
