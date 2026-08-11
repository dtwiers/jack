defmodule Jack.Media.RipInspector do
  @moduledoc """
  Inspects completed rip files and extracts display-oriented video metadata.
  """

  alias Jack.Ripper.CommandRunner

  require Logger

  @spec inspect_output(String.t()) :: {:ok, map()} | {:error, term()}
  def inspect_output(output_path) when is_binary(output_path) do
    with {:ok, file_path} <- find_playable_file(output_path),
         {:ok, metadata} <- inspect_file(file_path) do
      {:ok, Map.put(metadata, :file_path, file_path)}
    end
  end

  @spec file_present?(String.t() | nil) :: boolean()
  def file_present?(output_path) when is_binary(output_path) do
    match?({:ok, _file_path}, find_playable_file(output_path))
  end

  def file_present?(_), do: false

  @spec file_present?(String.t() | nil, String.t() | nil) :: boolean()
  def file_present?(file_path, _output_path) when is_binary(file_path),
    do: File.exists?(file_path)

  def file_present?(_file_path, output_path), do: file_present?(output_path)

  if Mix.env() == :test do
    def inspect_file_test(file_path), do: inspect_file(file_path)
    def decode_ffprobe_output_test(output), do: decode_ffprobe_output(output)
    def bit_depth_from_pix_fmt_test(pix_fmt), do: bit_depth_from_pix_fmt(pix_fmt)
    def hdr_test?(metadata), do: hdr?(metadata)
  end

  @spec find_playable_file(String.t()) :: {:ok, String.t()} | {:error, term()}
  def find_playable_file(output_path) when is_binary(output_path) do
    with {:ok, entries} <- File.ls(output_path) do
      files =
        entries
        |> Enum.filter(&String.ends_with?(&1, ".mkv"))
        |> Enum.map(&Path.join(output_path, &1))
        |> Enum.filter(&regular_nonempty_file?/1)

      case files do
        [file_path] -> {:ok, file_path}
        [] -> {:error, :file_not_found}
        _ -> {:error, :multiple_mkv_files}
      end
    end
  end

  defp regular_nonempty_file?(path) do
    match?({:ok, %File.Stat{type: :regular, size: size}} when size > 0, File.lstat(path))
  end

  defp inspect_file(file_path) do
    ffprobe = Application.get_env(:jack, :ffprobe, [])

    case CommandRunner.run(Keyword.fetch!(ffprobe, :executable), ffprobe_args(file_path),
           timeout: Keyword.fetch!(ffprobe, :timeout)
         ) do
      {:ok, output, 0} ->
        case decode_ffprobe_output(output) do
          {:ok, %{encoding: encoding, resolution: resolution} = metadata}
          when is_binary(encoding) and is_binary(resolution) ->
            {:ok, metadata}

          {:ok, _metadata} ->
            {:error, :ffprobe_incomplete_metadata}

          error ->
            error
        end

      {:ok, output, exit_code} ->
        {:error, {:ffprobe_failed, exit_code, output}}

      {:error, reason} ->
        {:error, {:ffprobe_failed, reason}}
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
