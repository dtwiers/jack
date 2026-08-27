defmodule Jack.Media.RipInspector do
  @moduledoc """
  Inspects completed rip files and extracts display-oriented video metadata.
  """

  alias Jack.Ripper.CommandRunner
  alias Jack.Ripper.Staging

  require Logger

  @spec inspect_output(String.t()) :: {:ok, map()} | {:error, term()}
  def inspect_output(output_path) when is_binary(output_path) do
    with :ok <- validate_configured_output_directory(output_path),
         {:ok, file_path} <- find_playable_file(output_path),
         {:ok, metadata} <- inspect_file(file_path) do
      {:ok, Map.put(metadata, :file_path, file_path)}
    end
  end

  @spec file_present?(String.t() | nil) :: boolean()
  def file_present?(output_path) when is_binary(output_path) do
    match?({:ok, _file_path}, inspect_output_presence(output_path))
  end

  def file_present?(_), do: false

  @spec file_present?(String.t() | nil, String.t() | nil) :: boolean()
  def file_present?(file_path, output_path) when is_binary(file_path) and is_binary(output_path),
    do: Staging.valid_output_file?(file_path, output_path) == :ok

  def file_present?(_file_path, output_path) when is_binary(output_path) do
    Staging.validate_output_directory(output_path) == :ok and file_present?(output_path)
  end

  def file_present?(_file_path, _output_path), do: false

  if Mix.env() == :test do
    def inspect_file_test(file_path), do: inspect_file(file_path)
    def decode_ffprobe_output_test(output), do: decode_ffprobe_output(output)
    def bit_depth_from_pix_fmt_test(pix_fmt), do: bit_depth_from_pix_fmt(pix_fmt)
    def hdr_test?(metadata), do: hdr?(metadata)
  end

  @spec find_playable_file(String.t()) :: {:ok, String.t()} | {:error, term()}
  def find_playable_file(output_path) when is_binary(output_path) do
    with {:ok, entries} <- File.ls(output_path) do
      mkv_files =
        entries
        |> Enum.filter(&String.ends_with?(&1, ".mkv"))
        |> Enum.map(&Path.join(output_path, &1))

      case mkv_files do
        [] -> {:error, :file_not_found}
        [file_path] -> single_mkv_file(file_path)
        _ -> {:error, :multiple_mkv_files}
      end
    end
  end

  defp single_mkv_file(path) do
    cond do
      match?({:ok, %File.Stat{type: :regular, size: size}} when size > 0, File.lstat(path)) ->
        {:ok, path}

      match?({:ok, %File.Stat{type: :regular, size: 0}}, File.lstat(path)) ->
        {:error, :empty_file}

      true ->
        {:error, :unprobeable_output}
    end
  end

  defp inspect_output_presence(output_path) do
    case validate_configured_output_directory(output_path) do
      :ok -> find_playable_file(output_path)
      error -> error
    end
  end

  defp validate_configured_output_directory(output_path) do
    case Keyword.fetch(Application.get_env(:jack, :rip, []), :staging_root) do
      {:ok, _root} -> Staging.validate_output_directory(output_path)
      :error -> :ok
    end
  end

  defp inspect_file(file_path) do
    case ffprobe_config() do
      {:ok, executable, timeout} -> run_ffprobe(executable, file_path, timeout)
      :error -> {:error, :invalid_ffprobe_configuration}
    end
  rescue
    error -> {:error, {:ffprobe_failed, {:runner_exception, Exception.message(error)}}}
  end

  defp ffprobe_config do
    ffprobe = Application.get_env(:jack, :ffprobe, [])

    case {Keyword.get(ffprobe, :executable), Keyword.get(ffprobe, :timeout)} do
      {executable, timeout} when is_binary(executable) and is_integer(timeout) and timeout > 0 ->
        {:ok, executable, timeout}

      _ ->
        :error
    end
  end

  defp run_ffprobe(executable, file_path, timeout) do
    case CommandRunner.run(executable, ffprobe_args(file_path), timeout: timeout) do
      {:ok, output, 0} -> validate_metadata(output)
      {:ok, output, exit_code} -> {:error, {:ffprobe_failed, exit_code, output}}
      {:error, reason} -> {:error, {:ffprobe_failed, reason}}
    end
  end

  defp validate_metadata(output) do
    case decode_ffprobe_output(output) do
      {:ok, %{encoding: encoding, resolution: resolution} = metadata}
      when is_binary(encoding) and is_binary(resolution) ->
        {:ok, metadata}

      {:ok, _metadata} ->
        {:error, :ffprobe_incomplete_metadata}
    end
  end

  defp ffprobe_args(file_path) do
    [
      "-v",
      "error",
      "-select_streams",
      "v:0",
      "-show_entries",
      "stream=codec_name,bits_per_raw_sample,pix_fmt,color_transfer,color_space,color_primaries,width,height",
      "-of",
      "default=noprint_wrappers=1:nokey=0",
      file_path
    ]
  end

  defp decode_ffprobe_output(output) do
    metadata =
      output
      |> String.split("\n", trim: true)
      |> Enum.reduce(%{}, fn line, acc ->
        case String.split(line, "=", parts: 2) do
          [key, value] -> Map.put(acc, key, value)
          _ -> acc
        end
      end)

    {:ok,
     %{
       encoding: blank_to_nil(metadata["codec_name"]),
       bit_depth: bit_depth_from_metadata(metadata),
       hdr: hdr?(metadata),
       resolution: resolution_from_metadata(metadata)
     }}
  end

  defp bit_depth_from_metadata(metadata) do
    metadata["bits_per_raw_sample"]
    |> blank_to_nil()
    |> case do
      nil -> bit_depth_from_pix_fmt(metadata["pix_fmt"])
      value -> String.to_integer(value)
    end
  rescue
    ArgumentError -> bit_depth_from_pix_fmt(metadata["pix_fmt"])
  end

  defp bit_depth_from_pix_fmt(nil), do: nil

  defp bit_depth_from_pix_fmt(pix_fmt) do
    case Regex.run(~r/p(10|12|14|16)(?:le|be)?$/, pix_fmt) do
      [_, value] -> String.to_integer(value)
      _ -> if String.contains?(pix_fmt, "p9"), do: 9, else: 8
    end
  rescue
    _ -> nil
  end

  defp hdr?(metadata) do
    values = [
      metadata["color_transfer"],
      metadata["color_space"],
      metadata["color_primaries"],
      metadata["pix_fmt"]
    ]

    Enum.any?(values, fn value ->
      value = String.downcase(to_string(value || ""))

      String.contains?(value, "smpte2084") or
        String.contains?(value, "arib-std-b67") or
        String.contains?(value, "bt2020")
    end)
  end

  defp resolution_from_metadata(%{"width" => width, "height" => height}) do
    "#{width}x#{height}"
  end

  defp resolution_from_metadata(_metadata), do: nil

  defp blank_to_nil(nil), do: nil
  defp blank_to_nil(""), do: nil
  defp blank_to_nil(value), do: value

  def log_failure(job_id, output_path, reason) do
    if Mix.env() != :test do
      Logger.warning(
        "Unable to inspect rip output for job #{job_id} at #{output_path}: #{inspect(reason)}"
      )
    end

    :ok
  end
end
