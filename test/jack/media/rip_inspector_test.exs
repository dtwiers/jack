defmodule Jack.Media.RipInspectorTest do
  use ExUnit.Case, async: false

  alias Jack.Media.RipInspector
  alias Jack.TestSupport.ApplicationEnv

  describe "file_present?/1" do
    test "returns true when an mkv file exists" do
      output_dir = unique_tmp_dir("rip_inspector_present")
      File.mkdir_p!(output_dir)
      File.write!(Path.join(output_dir, "movie.mkv"), "test")

      assert RipInspector.file_present?(output_dir)
    end

    test "returns false when an mkv file does not exist" do
      output_dir = unique_tmp_dir("rip_inspector_missing")
      File.mkdir_p!(output_dir)

      refute RipInspector.file_present?(output_dir)
      refute RipInspector.file_present?(nil)
    end
  end

  describe "decode_ffprobe_output/1" do
    test "extracts codec, bit depth, hdr, and resolution" do
      output = """
      codec_name=hevc
      bits_per_raw_sample=10
      pix_fmt=yuv420p10le
      color_transfer=smpte2084
      color_space=bt2020nc
      color_primaries=bt2020
      width=3840
      height=2160
      """

      assert {:ok, metadata} = RipInspector.decode_ffprobe_output_test(output)
      assert metadata.encoding == "hevc"
      assert metadata.bit_depth == 10
      assert metadata.hdr == true
      assert metadata.resolution == "3840x2160"
    end

    test "falls back to pix fmt for bit depth and handles missing data" do
      output = """
      codec_name=h264
      pix_fmt=yuv420p
      width=1920
      height=1080
      """

      assert {:ok, metadata} = RipInspector.decode_ffprobe_output_test(output)
      assert metadata.encoding == "h264"
      assert metadata.bit_depth == 8
      assert metadata.hdr == false
      assert metadata.resolution == "1920x1080"
    end
  end

  describe "bit_depth_from_pix_fmt/1" do
    test "parses higher bit depth pixel formats" do
      assert RipInspector.bit_depth_from_pix_fmt_test("yuv420p12le") == 12
      assert RipInspector.bit_depth_from_pix_fmt_test("yuv420p16be") == 16
      assert RipInspector.bit_depth_from_pix_fmt_test("yuv420p9le") == 9
      assert RipInspector.bit_depth_from_pix_fmt_test(nil) == nil
    end
  end

  describe "hdr?/1" do
    test "detects hdr-related color metadata" do
      assert RipInspector.hdr_test?(%{"color_transfer" => "smpte2084"})
      assert RipInspector.hdr_test?(%{"color_space" => "bt2020nc"})
      assert RipInspector.hdr_test?(%{"color_primaries" => "bt2020"})
      refute RipInspector.hdr_test?(%{"color_transfer" => "bt709"})
    end
  end

  describe "inspect_output/1" do
    test "returns file not found when no mkv exists" do
      output_dir = unique_tmp_dir("rip_inspector_no_file")
      File.mkdir_p!(output_dir)

      assert {:error, :file_not_found} = RipInspector.inspect_output(output_dir)
    end

    test "classifies an empty MKV" do
      output_dir = unique_tmp_dir("rip_inspector_empty")
      File.mkdir_p!(output_dir)
      File.write!(Path.join(output_dir, "movie.mkv"), "")

      assert {:error, :empty_file} = RipInspector.inspect_output(output_dir)
    end
  end

  test "does not report an external file as a configured Rip output" do
    root = unique_tmp_dir("rip_inspector_root")
    output_dir = Path.join(root, "rip-1/attempt-1")
    external = unique_tmp_dir("rip_inspector_external")
    file_path = Path.join(external, "movie.mkv")
    File.mkdir_p!(output_dir)
    File.mkdir_p!(external)
    File.write!(file_path, "output")
    ApplicationEnv.put(:jack, :rip, staging_root: root)

    refute RipInspector.file_present?(file_path, output_dir)
  end

  describe "log_failure/3" do
    test "returns ok in test env" do
      assert :ok = RipInspector.log_failure("job-1", "/tmp/output", :file_not_found)
    end
  end

  defp unique_tmp_dir(prefix) do
    path = Path.join(System.tmp_dir!(), "#{prefix}_#{System.unique_integer([:positive])}")
    ExUnit.Callbacks.on_exit(fn -> File.rm_rf(path) end)
    path
  end
end
