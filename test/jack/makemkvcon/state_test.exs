defmodule Jack.Makemkvcon.StateTest do
  use ExUnit.Case, async: true

  alias Jack.Makemkvcon.State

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

  describe "new/0" do
    test "creates an empty state" do
      state = State.new()

      assert state.drives == %{}
      assert state.disc == nil
      assert state.messages == []
      assert %State.Progress{} = state.progress
      assert state.operation.phase == :idle
    end
  end

  describe "apply_message/2 with DRV" do
    test "adds drive to state" do
      state = State.new()

      msg = %DriveScanMessage{
        index: 0,
        status: :closed,
        disc_type: :blu_ray,
        device_name: "/dev/sr0",
        drive_name: "BD-RE Drive",
        disc_name: "TESTDISC"
      }

      state = State.apply_message(state, msg)

      assert map_size(state.drives) == 1
      assert state.drives[0].disc_name == "TESTDISC"
      assert state.drives[0].status == :closed
    end

    test "updates existing drive" do
      state = State.new()

      msg1 = %DriveScanMessage{
        index: 0,
        status: :open,
        disc_type: nil,
        device_name: "/dev/sr0",
        drive_name: "Drive",
        disc_name: ""
      }

      msg2 = %DriveScanMessage{
        index: 0,
        status: :closed,
        disc_type: :blu_ray,
        device_name: "/dev/sr0",
        drive_name: "Drive",
        disc_name: "NEWDISC"
      }

      state = State.apply_message(state, msg1)
      state = State.apply_message(state, msg2)

      assert state.drives[0].disc_name == "NEWDISC"
      assert state.drives[0].status == :closed
    end
  end

  describe "apply_message/2 with TCOUNT" do
    test "sets title count on disc" do
      state = State.new()
      msg = %DiscInfoOutputMessage{count: 13}

      state = State.apply_message(state, msg)

      assert state.disc != nil
      assert state.disc.title_count == 13
    end
  end

  describe "apply_message/2 with CINFO" do
    test "accumulates disc attributes" do
      state = State.new()

      state =
        State.apply_message(state, %DiscInformation{id: 1, code: 6209, value: "Blu-ray disc"})

      state = State.apply_message(state, %DiscInformation{id: 2, code: 0, value: "Superman"})
      state = State.apply_message(state, %DiscInformation{id: 32, code: 0, value: "SUPERMAN"})

      assert state.disc.disc_type == "Blu-ray disc"
      assert state.disc.disc_name == "Superman"
      assert state.disc.volume_name == "SUPERMAN"
      assert state.disc.attributes[1] == "Blu-ray disc"
    end
  end

  describe "apply_message/2 with TINFO" do
    test "creates title and accumulates attributes" do
      state = State.new()

      state =
        State.apply_message(state, %TitleInformation{
          title: 0,
          id: 2,
          code: 0,
          value: "Main Title"
        })

      state =
        State.apply_message(state, %TitleInformation{title: 0, id: 9, code: 0, value: "2:00:00"})

      state =
        State.apply_message(state, %TitleInformation{
          title: 0,
          id: 11,
          code: 0,
          value: "1234567890"
        })

      assert state.disc != nil
      assert map_size(state.disc.titles) == 1

      title = state.disc.titles[0]
      assert title.name == "Main Title"
      assert title.duration == "2:00:00"
      assert title.size_bytes == 1_234_567_890
      assert title.attributes[2] == "Main Title"
    end

    test "handles multiple titles" do
      state = State.new()

      state =
        State.apply_message(state, %TitleInformation{title: 0, id: 2, code: 0, value: "First"})

      state =
        State.apply_message(state, %TitleInformation{title: 1, id: 2, code: 0, value: "Second"})

      state =
        State.apply_message(state, %TitleInformation{title: 2, id: 2, code: 0, value: "Third"})

      assert map_size(state.disc.titles) == 3
      assert state.disc.titles[0].name == "First"
      assert state.disc.titles[1].name == "Second"
      assert state.disc.titles[2].name == "Third"
    end
  end

  describe "apply_message/2 with SINFO" do
    test "accumulates streams within title" do
      state = State.new()

      state =
        State.apply_message(state, %TitleInformation{title: 0, id: 2, code: 0, value: "Main"})

      state =
        State.apply_message(state, %StreamInformation{
          title_index: 0,
          stream_index: 0,
          id: 1,
          code: 6201,
          value: "Video"
        })

      state =
        State.apply_message(state, %StreamInformation{
          title_index: 0,
          stream_index: 0,
          id: 5,
          code: 0,
          value: "V_MPEG4/ISO/AVC"
        })

      state =
        State.apply_message(state, %StreamInformation{
          title_index: 0,
          stream_index: 1,
          id: 1,
          code: 6202,
          value: "Audio"
        })

      state =
        State.apply_message(state, %StreamInformation{
          title_index: 0,
          stream_index: 2,
          id: 1,
          code: 6203,
          value: "Subtitles"
        })

      title = state.disc.titles[0]
      assert length(title.streams) == 3

      video = Enum.find(title.streams, fn s -> s.stream_index == 0 end)
      assert video.track_type == :video
      assert video.codec_id == "V_MPEG4/ISO/AVC"

      audio = Enum.find(title.streams, fn s -> s.stream_index == 1 end)
      assert audio.track_type == :audio

      subs = Enum.find(title.streams, fn s -> s.stream_index == 2 end)
      assert subs.track_type == :subtitles
    end
  end

  describe "apply_message/2 with progress" do
    test "accumulates progress state" do
      state = State.new()

      state =
        State.apply_message(state, %TotalProgressTitle{
          code: 5024,
          id: 0,
          name: "Saving all titles to MKV files"
        })

      state =
        State.apply_message(state, %CurrentProgressTitle{
          code: 5017,
          id: 0,
          name: "Saving to MKV file"
        })

      state =
        State.apply_message(state, %ProgressBarValues{
          current: 1000,
          total: 5000,
          max: 65_536,
          normalized_current: 0.015,
          normalized_total: 0.076
        })

      assert state.progress.total.name == "Saving all titles to MKV files"
      assert state.progress.current.name == "Saving to MKV file"
      assert state.progress.values.current == 1000
      assert state.progress.values.total == 5000
      assert state.progress.values.max == 65_536
    end
  end

  describe "apply_message/2 with operation messages" do
    test "sets phase to completed on success" do
      state = State.new()

      msg = %Message{
        code: 5011,
        flags: 0,
        count: 0,
        message: "Operation successfully completed",
        format: "",
        params: []
      }

      state = State.apply_message(state, msg)

      assert state.operation.phase == :completed
      assert state.errors == []
    end

    test "sets phase to error and records error message" do
      state = State.new()

      msg = %Message{
        code: 5012,
        flags: 0,
        count: 0,
        message: "Error occurred",
        format: "",
        params: []
      }

      state = State.apply_message(state, msg)

      assert state.operation.phase == :error
      assert state.errors == ["Error occurred"]
    end
  end
end
