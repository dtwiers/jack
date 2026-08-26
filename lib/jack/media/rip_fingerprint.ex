defmodule Jack.Media.RipFingerprint do
  @moduledoc false

  alias Jack.Ripper.State.{Disc, Title}

  @version 1

  def from_disc_title(%Disc{} = disc, %Title{} = title) do
    disc_snapshot = %{
      "type" => normalize_atom(disc.disc_type),
      "name" => normalize_string(disc.name),
      "volume" => normalize_string(disc.volume_name)
    }

    title_snapshot = %{
      "index" => title.index,
      "source_file" => normalize_string(title.source_file),
      "size_bytes" => title.size_bytes,
      "duration" => normalize_string(title.duration),
      "segment_map" => normalize_segment_map(title.segment_map)
    }

    %{
      disc_snapshot: disc_snapshot,
      title_snapshot: title_snapshot,
      fingerprint: fingerprint(disc_snapshot, title_snapshot)
    }
  end

  def fingerprint(disc_snapshot, title_snapshot)
      when is_map(disc_snapshot) and is_map(title_snapshot) do
    canonical = [
      @version,
      Map.get(disc_snapshot, "type"),
      Map.get(disc_snapshot, "name"),
      Map.get(disc_snapshot, "volume"),
      Map.get(title_snapshot, "index"),
      Map.get(title_snapshot, "source_file"),
      Map.get(title_snapshot, "size_bytes"),
      Map.get(title_snapshot, "duration"),
      Map.get(title_snapshot, "segment_map", [])
    ]

    :crypto.hash(:sha256, :erlang.term_to_binary(canonical))
    |> Base.encode16(case: :lower)
  end

  defp normalize_atom(nil), do: nil
  defp normalize_atom(value), do: value |> Atom.to_string() |> normalize_string()
  defp normalize_string(nil), do: nil
  defp normalize_string(value), do: value |> to_string() |> String.trim()

  defp normalize_segment_map(nil), do: []

  defp normalize_segment_map(value) do
    value
    |> to_string()
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)
  end
end
