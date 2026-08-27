defmodule Jack.Ripper.MakeMKVDiscValidatorTest do
  use ExUnit.Case, async: false

  import Mox

  alias Jack.Media.RipFingerprint
  alias Jack.Ripper.{MakeMKVDiscValidator, ProcessRunnerMock, State}
  alias Jack.TestSupport.MasterStatus

  setup :verify_on_exit!
  setup :isolate_master_status

  test "accepts an expected fingerprint from the validation scan" do
    expect_validation_scan()

    assert :ok = MakeMKVDiscValidator.validate(4, expected_fingerprint())
  end

  test "keeps validation progress attached after a drive record" do
    expect_validation_scan([
      {:line, drive_record()},
      {:line, "PRGT:5018,0,\"Reading disc\""},
      {:line, "PRGC:5018,0,\"Reading title\""},
      {:line, "PRGV:10,20,100"},
      {:line, "CINFO:32,0,\"EXAMPLE\""},
      {:line, "TINFO:0,2,0,\"Main Feature\""},
      {:line, "TINFO:0,9,0,\"00:01:00\""},
      {:line, "TINFO:0,11,0,\"100\""},
      {:line, "TINFO:0,16,0,\"00000.m2ts\""},
      {:line, "TINFO:0,26,0,\"00000.m2ts\""},
      {:exit, 0}
    ])

    assert :ok = MakeMKVDiscValidator.validate(4, expected_fingerprint())
  end

  test "rejects a populated disc with a different fingerprint" do
    expect_validation_scan()

    assert {:error, :disc_mismatch} =
             MakeMKVDiscValidator.validate(4, expected_fingerprint(%{source_file: "other.m2ts"}))
  end

  test "reports a disc with no titles as missing" do
    expect_validation_scan([{:line, drive_record()}, {:exit, 0}])

    assert {:error, :disc_missing} = MakeMKVDiscValidator.validate(4, expected_fingerprint())
  end

  test "reports a validation process failure" do
    expect_validation_scan([{:exit, 127}])

    assert {:error, {:validation_failed, 127}} =
             MakeMKVDiscValidator.validate(4, expected_fingerprint())
  end

  defp isolate_master_status(_context) do
    MasterStatus.setup_isolated_master_status()
  end

  defp expect_validation_scan(records \\ validation_records()) do
    expect(ProcessRunnerMock, :stream, fn on_port_open, args ->
      assert ["-r", "--messages=-stdout", "--progress=-stdout", "info", "disc:4"] == args
      on_port_open.(self())
      records
    end)
  end

  defp expected_fingerprint(overrides \\ %{}) do
    disc = %State.Disc{disc_type: :blu_ray, name: "Example Disc", volume_name: "EXAMPLE"}

    title =
      struct(
        %State.Title{
          index: 0,
          name: "Main Feature",
          duration: "00:01:00",
          size_bytes: 100,
          source_file: "00000.m2ts",
          segment_map: "00000.m2ts"
        },
        overrides
      )

    RipFingerprint.from_disc_title(disc, title).fingerprint
  end

  defp validation_records do
    [
      {:line, drive_record()},
      {:line, "CINFO:32,0,\"EXAMPLE\""},
      {:line, "TINFO:0,2,0,\"Main Feature\""},
      {:line, "TINFO:0,9,0,\"00:01:00\""},
      {:line, "TINFO:0,11,0,\"100\""},
      {:line, "TINFO:0,16,0,\"00000.m2ts\""},
      {:line, "TINFO:0,26,0,\"00000.m2ts\""},
      {:exit, 0}
    ]
  end

  defp drive_record do
    "DRV:4,1,999,12,\"Example Drive\",\"Example Disc\",\"/dev/sr4\""
  end
end
