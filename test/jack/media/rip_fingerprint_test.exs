defmodule Jack.Media.RipFingerprintTest do
  use ExUnit.Case, async: true

  alias Jack.Media.RipFingerprint
  alias Jack.Ripper.State.{Disc, Title}

  test "normalizes snapshots into a deterministic fingerprint" do
    disc = %Disc{
      disc_type: :blu_ray,
      name: "  Example Disc  ",
      volume_name: "EXAMPLE_DISC"
    }

    title = %Title{
      index: 3,
      source_file: "00003.m2ts",
      size_bytes: 42_000,
      duration: "01:32:10",
      segment_map: "00003.m2ts,00004.m2ts"
    }

    assert %{
             disc_snapshot: disc_snapshot,
             title_snapshot: title_snapshot,
             fingerprint: fingerprint
           } =
             RipFingerprint.from_disc_title(disc, title)

    assert disc_snapshot == %{
             "type" => "blu_ray",
             "name" => "Example Disc",
             "volume" => "EXAMPLE_DISC"
           }

    assert title_snapshot == %{
             "index" => 3,
             "source_file" => "00003.m2ts",
             "size_bytes" => 42_000,
             "duration" => "01:32:10",
             "segment_map" => ["00003.m2ts", "00004.m2ts"]
           }

    assert fingerprint == RipFingerprint.fingerprint(disc_snapshot, title_snapshot)
  end

  test "changes the fingerprint when a selected-title characteristic changes" do
    disc_snapshot = %{"type" => "dvd", "name" => "Example", "volume" => "EXAMPLE"}

    title_snapshot = %{
      "index" => 0,
      "source_file" => "VTS_01_1.VOB",
      "size_bytes" => 10,
      "duration" => "01:00:00",
      "segment_map" => ["VTS_01_1.VOB"]
    }

    refute RipFingerprint.fingerprint(disc_snapshot, title_snapshot) ==
             RipFingerprint.fingerprint(disc_snapshot, %{title_snapshot | "size_bytes" => 11})
  end
end
