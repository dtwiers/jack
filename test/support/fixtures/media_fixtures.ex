defmodule Jack.MediaFixtures do
  @moduledoc """
  This module defines test helpers for creating
  entities via the `Jack.Media` context.
  """

  @doc """
  Generate a rip.
  """
  def rip_fixture(scope, attrs \\ %{}) do
    attrs =
      Enum.into(attrs, %{
        disc_name: "some disc_name",
        title_name: "Main Feature",
        drive_index: 42,
        title_index: 0,
        status: :pending,
        disc_fingerprint: "fixture-fingerprint-#{System.unique_integer([:positive])}",
        disc_snapshot: %{"type" => "blu_ray", "name" => "some disc_name", "volume" => "fixture"},
        title_snapshot: %{
          "index" => 0,
          "source_file" => "00000.m2ts",
          "size_bytes" => 1,
          "duration" => "00:00:01",
          "segment_map" => ["00000.m2ts"]
        }
      })

    {:ok, rip} = Jack.Media.create_rip(scope, attrs)
    rip
  end
end
