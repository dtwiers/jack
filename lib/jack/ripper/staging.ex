defmodule Jack.Ripper.Staging do
  @moduledoc false

  def root do
    case Application.get_env(:jack, :rip, []) |> Keyword.get(:staging_root) do
      root when is_binary(root) ->
        if Path.type(root) == :absolute,
          do: {:ok, Path.expand(root)},
          else: {:error, :invalid_staging_root}

      _ ->
        {:error, :invalid_staging_root}
    end
  end

  def ensure_root do
    with {:ok, root} <- root(),
         :ok <- File.mkdir_p(root) do
      validate_root(root)
    end
  end

  def prepare_attempt(rip_id, attempt_number)
      when is_integer(rip_id) and is_integer(attempt_number) do
    with {:ok, root} <- root(),
         :ok <- validate_root(root),
         {:ok, rip_root} <- contained_path(root, rip_id),
         :ok <- ensure_directory(rip_root),
         {:ok, path} <- contained_path(root, rip_id, attempt_number),
         :ok <- create_fresh_directory(path),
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

  def valid_output_file?(file_path, output_directory)
      when is_binary(file_path) and is_binary(output_directory) do
    with {:ok, staging_root} <- root(),
         :ok <- validate_root(staging_root),
         :ok <- validate_output_directory(output_directory),
         :ok <- ensure_contained(output_directory, file_path),
         :ok <- reject_symlinks(staging_root, file_path),
         {:ok, %File.Stat{type: :regular, size: size}} <- File.lstat(file_path),
         true <- size > 0 do
      :ok
    else
      false -> {:error, :empty_file}
      {:ok, _} -> {:error, :not_regular_file}
      {:error, reason} -> {:error, reason}
    end
  end

  def rename_output_file(rip_id, output_directory, source_path, desired_filename)
      when is_integer(rip_id) and is_binary(output_directory) and is_binary(source_path) and
             is_binary(desired_filename) do
    with :ok <- validate_attempt_directory(rip_id, output_directory),
         :ok <- valid_output_file?(source_path, output_directory),
         {:ok, destination} <- desired_output_path(output_directory, desired_filename),
         :ok <- rename_file(source_path, destination),
         :ok <- valid_output_file?(destination, output_directory) do
      {:ok, destination}
    end
  end

  def validate_output_directory(directory) when is_binary(directory) do
    with {:ok, staging_root} <- root(),
         :ok <- validate_root(staging_root),
         :ok <- ensure_contained(staging_root, directory),
         :ok <- reject_symlinks(staging_root, directory),
         {:ok, %File.Stat{type: :directory}} <- File.lstat(directory) do
      :ok
    else
      {:ok, _} -> {:error, :invalid_attempt_directory}
      {:error, reason} -> {:error, reason}
    end
  end

  def validate_attempt_directory(rip_id, directory)
      when is_integer(rip_id) and is_binary(directory) do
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

  defp ensure_directory(path) do
    case File.lstat(path) do
      {:ok, %File.Stat{type: :directory}} ->
        :ok

      {:ok, %File.Stat{type: :symlink}} ->
        {:error, :symlink_not_allowed}

      {:ok, _} ->
        {:error, :invalid_staging_path}

      {:error, :enoent} ->
        case File.mkdir(path) do
          :ok -> :ok
          {:error, :eexist} -> ensure_directory(path)
          {:error, reason} -> {:error, reason}
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp create_fresh_directory(path) do
    case File.lstat(path) do
      {:ok, stat} -> existing_attempt_directory(path, stat)
      {:error, :enoent} -> make_directory(path)
      {:error, reason} -> {:error, reason}
    end
  end

  defp existing_attempt_directory(_path, %File.Stat{type: :symlink}),
    do: {:error, :symlink_not_allowed}

  defp existing_attempt_directory(path, %File.Stat{type: :directory}),
    do: recreate_empty_directory(path)

  defp existing_attempt_directory(_path, _stat), do: {:error, :invalid_attempt_directory}

  defp make_directory(path) do
    case File.mkdir(path) do
      :ok -> :ok
      {:error, :eexist} -> create_fresh_directory(path)
      {:error, reason} -> {:error, reason}
    end
  end

  defp recreate_empty_directory(path) do
    case File.ls(path) do
      {:ok, []} ->
        with :ok <- File.rmdir(path), do: create_fresh_directory(path)

      {:ok, _entries} ->
        {:error, :attempt_directory_exists}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp desired_output_path(directory, filename) do
    cond do
      filename in ["", ".", ".."] ->
        {:error, :invalid_desired_filename}

      String.contains?(filename, ["/", "\\", <<0>>]) ->
        {:error, :invalid_desired_filename}

      String.ends_with?(String.downcase(filename), ".mkv") ->
        {:error, :invalid_desired_filename}

      byte_size(filename) > 251 ->
        {:error, :invalid_desired_filename}

      true ->
        path = Path.join(directory, filename <> ".mkv")

        case ensure_contained(directory, path) do
          :ok -> {:ok, path}
          error -> error
        end
    end
  end

  defp rename_file(path, path), do: :ok

  defp rename_file(source_path, destination) do
    case File.lstat(destination) do
      {:error, :enoent} -> File.rename(source_path, destination)
      {:ok, _stat} -> {:error, :output_filename_conflict}
      {:error, reason} -> {:error, reason}
    end
  end

  defp contained_path(root, rip_id, attempt_number \\ nil) do
    parts =
      [root, "rip-#{rip_id}"] ++ if(attempt_number, do: ["attempt-#{attempt_number}"], else: [])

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
      |> Enum.reduce_while({:ok, root}, &check_path_component/2)
      |> normalize_symlink_check()
    end
  end

  defp check_path_component(part, {:ok, current}) do
    path = Path.join(current, part)
    check_path_status(path, File.lstat(path))
  end

  defp check_path_status(_path, {:ok, %File.Stat{type: :symlink}}),
    do: {:halt, {:error, :symlink_not_allowed}}

  defp check_path_status(path, {:ok, _stat}), do: {:cont, {:ok, path}}
  defp check_path_status(path, {:error, :enoent}), do: {:cont, {:ok, path}}
  defp check_path_status(_path, {:error, reason}), do: {:halt, {:error, reason}}

  defp normalize_symlink_check({:ok, _current}), do: :ok
  defp normalize_symlink_check(error), do: error
end
