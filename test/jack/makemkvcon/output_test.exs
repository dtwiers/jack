defmodule Jack.Makemkvcon.OutputTest do
  use ExUnit.Case, async: true

  alias Jack.Makemkvcon.Messages.{
    CurrentProgressTitle,
    DiscInfoOutputMessage,
    DiscInformation,
    DriveScanMessage,
    Message,
    ProgressBarValues,
    StreamInformation,
    TitleInformation,
    TotalProgressTitle
  }

  alias Jack.Makemkvcon.State

  alias Jack.Makemkvcon.Output

  describe "parse_line/1" do
    test "parses DRV message" do
      line =
        "DRV:0,2,999,12,\"BD-RE HL-DT-ST BD-RE BU40N 1.00 MZFKCT90354\",\"SUPERMAN\",\"/dev/sr0\""

      assert %DriveScanMessage{
               index: 0,
               status: :closed,
               disc_type: :blu_ray,
               device_name: "/dev/sr0",
               drive_name: "BD-RE HL-DT-ST BD-RE BU40N 1.00 MZFKCT90354",
               disc_name: "SUPERMAN"
             } = Output.parse_line(line)
    end

    test "parses empty DRV message" do
      line = "DRV:1,256,999,0,\"\",\"\",\"\""

      assert %DriveScanMessage{
               index: 1,
               status: :not_attached,
               disc_type: :unknown,
               device_name: "",
               drive_name: "",
               disc_name: ""
             } = Output.parse_line(line)
    end

    test "parses MSG message" do
      line =
        "MSG:1005,0,1,\"MakeMKV v1.18.2 linux(x64-release) started\",\"%1 started\",\"MakeMKV v1.18.2 linux(x64-release)\""

      assert %Message{
               code: 1005,
               flags: 0,
               count: 1,
               message: "MakeMKV v1.18.2 linux(x64-release) started",
               format: "%1 started",
               params: ["MakeMKV v1.18.2 linux(x64-release)"]
             } = Output.parse_line(line)
    end

    test "parses TCOUNT message" do
      line = "TCOUNT:13"

      assert %DiscInfoOutputMessage{count: 13} = Output.parse_line(line)
    end

    test "parses CINFO message" do
      line = "CINFO:1,6209,\"Blu-ray disc\""

      assert %DiscInformation{
               id: 1,
               code: 6209,
               value: "Blu-ray disc"
             } = Output.parse_line(line)
    end

    test "parses TINFO message" do
      line = "TINFO:0,2,0,\"Superman\""

      assert %TitleInformation{
               title: 0,
               id: 2,
               code: 0,
               value: "Superman"
             } = Output.parse_line(line)
    end

    test "parses SINFO message" do
      line = "SINFO:0,0,1,6201,\"Video\""

      assert %StreamInformation{
               title_index: 0,
               stream_index: 0,
               id: 1,
               code: 6201,
               value: "Video"
             } = Output.parse_line(line)
    end

    test "parses PRGT message" do
      line = "PRGT:5018,0,\"Scanning CD-ROM devices\""

      assert %TotalProgressTitle{
               code: 5018,
               id: 0,
               name: "Scanning CD-ROM devices"
             } = Output.parse_line(line)
    end

    test "parses PRGC message" do
      line = "PRGC:3400,0,\"Processing AV clips\""

      assert %CurrentProgressTitle{
               code: 3400,
               id: 0,
               name: "Processing AV clips"
             } = Output.parse_line(line)
    end

    test "parses PRGV message" do
      line = "PRGV:12345,23456,65536"

      result = Output.parse_line(line)

      assert %ProgressBarValues{
               current: 12_345,
               total: 23_456,
               max: 65_536
             } = result

      assert_in_delta result.normalized_current, 12_345 / 65_536, 0.0001
      assert_in_delta result.normalized_total, 23_456 / 65_536, 0.0001
    end

    test "returns nil for empty lines" do
      assert Output.parse_line("") == nil
      assert Output.parse_line("   ") == nil
    end

    test "returns {:unknown, parts} for unrecognized lines" do
      assert {:unknown, _} = Output.parse_line("UNKNOWN:some,data")
    end
  end

  describe "accumulate_messages/2" do
    test "accumulates messages into state" do
      messages = [
        %Jack.Makemkvcon.Messages.DriveScanMessage{
          index: 0,
          status: :closed,
          disc_type: :blu_ray,
          device_name: "/dev/sr0",
          drive_name: "Test Drive",
          disc_name: "Test Disc"
        }
      ]

      state = Output.accumulate_messages(messages)

      assert map_size(state.drives) == 1
      assert state.drives[0].disc_name == "Test Disc"
    end

    test "accumulates with initial state" do
      initial = State.new()

      messages = [
        %Jack.Makemkvcon.Messages.DriveScanMessage{
          index: 0,
          status: :closed,
          disc_type: :blu_ray,
          device_name: "/dev/sr0",
          drive_name: "Test Drive",
          disc_name: "Test Disc"
        }
      ]

      state = Output.accumulate_messages(messages, initial)

      assert map_size(state.drives) == 1
    end
  end

  describe "accumulate_state/2" do
    test "builds disc state from info output" do
      output = """
      DRV:0,2,999,12,"BD-RE HL-DT-ST BD-RE BU40N 1.00","SUPERMAN","/dev/sr0"
      TCOUNT:2
      CINFO:1,6209,"Blu-ray disc"
      CINFO:2,0,"Superman"
      TINFO:0,2,0,"Title One"
      TINFO:0,9,0,"1:30:00"
      SINFO:0,0,1,6201,"Video"
      SINFO:0,1,1,6202,"Audio"
      TINFO:1,2,0,"Title Two"
      """

      state = Output.accumulate_state(output)

      assert map_size(state.drives) == 1
      assert state.disc != nil
      assert state.disc.title_count == 2
      assert state.disc.disc_name == "Superman"
      assert map_size(state.disc.titles) == 2

      title0 = state.disc.titles[0]
      assert title0.name == "Title One"
      assert title0.duration == "1:30:00"
      assert length(title0.streams) == 2

      video_stream = Enum.find(title0.streams, fn s -> s.track_type == :video end)
      assert video_stream != nil
      assert video_stream.codec_id == "V_MPEG4/ISO/AVC" || video_stream.attributes[1] == "Video"
    end

    test "accumulates progress state from mkv output" do
      output = """
      PRGT:5018,0,"Scanning CD-ROM devices"
      PRGC:5018,0,"Scanning CD-ROM devices"
      PRGV:0,0,65536
      PRGV:32768,16384,65536
      PRGV:65536,65536,65536
      """

      state = Output.accumulate_state(output)

      assert state.progress != nil
      assert state.progress.total != nil
      assert state.progress.total.name == "Scanning CD-ROM devices"
      assert state.progress.values != nil
      assert state.progress.values.max == 65_536
    end

    test "accumulates messages" do
      output = """
      MSG:1005,0,1,"Started","%1 started","MakeMKV"
      MSG:5075,131072,2,"Update available","Update available","1.18.3","http://example.com"
      """

      state = Output.accumulate_state(output)

      assert length(state.messages) == 2
    end
  end
end
