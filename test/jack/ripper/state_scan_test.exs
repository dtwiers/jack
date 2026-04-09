defmodule Jack.Ripper.StateScanTest do
  use ExUnit.Case, async: true

  import Mox
  alias Jack.MasterStatus
  alias Jack.Ripper.Coordinator
  alias Jack.Ripper.Parser
  alias Jack.Ripper.Parser.Messages.{CurrentProgressTitle, ProgressBarValues, TotalProgressTitle}
  alias Jack.Ripper.ProcessMock
  alias Jack.Ripper.ProcessRunnerMock
  alias Jack.Ripper.State
  alias Jack.Ripper.State.Drive
  alias Jack.Ripper.State.Progress

  setup :verify_on_exit!

  setup do
    Application.put_env(:jack, :ripper_process, ProcessMock)
    Application.put_env(:jack, :ripper_process_runner, ProcessRunnerMock)
    Mox.stub_with(ProcessMock, Jack.Ripper.Process)

    on_exit(fn ->
      Application.put_env(:jack, :ripper_process, Jack.Ripper.Process)
      Application.put_env(:jack, :ripper_process_runner, Jack.Ripper.Process)
    end)

    :ok
  end

  describe "scan operation state building" do
    test "reducing parsed scan messages builds the expected scan state" do
      fixture =
        File.read!(
          "test/support/files/makemkvcon_-r_--messages=-stdout_--progress=-stdout_info_disc_9999_open_drive.txt"
        )

      messages = Parser.parse_output(fixture)

      first_message = hd(messages)
      first_state = State.reduce(first_message, State.new(), drive_index: 9999, operation: :scan)

      assert %State{} = first_state

      final_state =
        Enum.reduce(messages, State.new(), fn message, state ->
          State.reduce(message, state, drive_index: 9999, operation: :scan)
        end)

      assert [%Drive{} | _] = final_state.system.drives
      assert length(final_state.system.drives) == 16

      assert %Progress{
               overall_task: "Scanning CD-ROM devices",
               current_task: "Scanning CD-ROM devices",
               total_progress: 0,
               current_progress: 0,
               max: 65_536
             } = final_state.system.progress

      assert Enum.map(final_state.system.messages, & &1.code) == [5010, 5075, 1005]

      assert final_state.system.errors == []

      assert Enum.any?(final_state.system.drives, fn drive ->
               drive.index == 0 and drive.status == :open and drive.device_name == "/dev/sr0"
             end)
    end

    test "coordinator scan builds master status from makemkvcon output" do
      fixture =
        File.read!(
          "test/support/files/makemkvcon_-r_--messages=-stdout_--progress=-stdout_info_disc_9999_open_drive.txt"
        )

      lines =
        fixture
        |> String.split("\n", trim: true)
        |> Enum.map(&{:line, &1})
        |> Kernel.++([{:exit, 0}])

      parent = self()

      expect(ProcessRunnerMock, :stream, fn _on_port_open,
                                            [
                                              "-r",
                                              "--message=-stdout",
                                              "--progress=-stdout",
                                              "info",
                                              "disc:9999"
                                            ] ->
        Stream.each(lines, fn item -> send(parent, {:streamed, item}) end)
      end)

      task = Coordinator.scan()

      assert_receive {:streamed,
                      {:line,
                       "MSG:1005,0,1,\"MakeMKV v1.18.2 linux(x64-release) started\",\"%1 started\",\"MakeMKV v1.18.2 linux(x64-release)\""}}

      assert %Task{} = task
      assert Task.await(task, 1_000) == :ok

      state = MasterStatus.get_state()

      assert %State{} = state.ripper_state
      assert length(state.ripper_state.system.drives) == 16

      assert %Progress{
               overall_task: "Scanning CD-ROM devices",
               current_task: "Scanning CD-ROM devices",
               total_progress: 0,
               current_progress: 0,
               max: 65_536
             } = state.ripper_state.system.progress

      assert Enum.map(state.ripper_state.system.messages, & &1.code) == [5010, 5075, 1005]

      assert Enum.any?(state.ripper_state.system.drives, fn drive ->
               drive.index == 0 and drive.status == :open and drive.device_name == "/dev/sr0"
             end)

      assert state.ripper_state.system.errors == []
    end

    test "master status can stop an in-progress scan globally" do
      parent = self()
      caller = self()

      fake_port = Port.open({:spawn, "cat"}, [])

      expect(ProcessRunnerMock, :stream, fn on_port_open,
                                            [
                                              "-r",
                                              "--message=-stdout",
                                              "--progress=-stdout",
                                              "info",
                                              "disc:9999"
                                            ] ->
        on_port_open.(fake_port)
        send(parent, {:scan_stream_started, self()})

        Stream.resource(
          fn -> :running end,
          fn
            :running ->
              receive do
                :release_exit -> {[{:exit, 0}], :done}
              after
                50 ->
                  {[{:line, "PRGV:0,0,65536"}], :running}
              end

            :done ->
              {:halt, :done}
          end,
          fn _ -> send(caller, :stream_disposed) end
        )
      end)

      task = Coordinator.scan()

      assert_receive {:scan_stream_started, worker_pid}

      expect(ProcessMock, :kill, fn port ->
        assert port == fake_port
        send(worker_pid, :release_exit)
        send(parent, :kill_called)
        :ok
      end)

      allow(ProcessMock, self(), Jack.MasterStatus)

      assert MasterStatus.stop_scan() == :ok

      assert_receive :kill_called, 1_000
      assert_receive :stream_disposed, 1_000
      assert Task.await(task, 1_000) == :ok
      refute Process.alive?(worker_pid)
      assert MasterStatus.get_state().ripper_state.system.status == :cancelled
    end

    test "registering an info operation attaches progress state to an existing scanned drive" do
      scan_fixture =
        File.read!(
          "test/support/files/makemkvcon_-r_--messages=-stdout_--progress=-stdout_info_disc_9999_open_drive.txt"
        )

      scanned_state =
        scan_fixture
        |> Parser.parse_output()
        |> Enum.reduce(State.new(), fn message, state ->
          State.reduce(message, state, drive_index: 9999, operation: :scan)
        end)

      drive_before = Enum.find(scanned_state.system.drives, &(&1.index == 0))
      refute is_nil(drive_before)
      assert drive_before.status == :open
      assert drive_before.device_name == "/dev/sr0"

      info_messages = [
        %TotalProgressTitle{code: 5018, id: 0, name: "Scanning CD-ROM devices"},
        %CurrentProgressTitle{code: 5018, id: 0, name: "Scanning CD-ROM devices"},
        %ProgressBarValues{
          current: 0,
          total: 0,
          max: 65_536,
          normalized_current: 0.0,
          normalized_total: 0.0
        }
      ]

      scanned_state_with_info_operation =
        %{
          scanned_state
          | system: %{
              scanned_state.system
              | drives: attach_info_operation(scanned_state.system.drives, 0)
            }
        }

      drive_with_operation =
        Enum.find(scanned_state_with_info_operation.system.drives, &(&1.index == 0))

      assert %State.InfoOperation{} = drive_with_operation.operation
      assert %State.Progress{} = drive_with_operation.operation.progress

      [first_message | remaining_messages] = info_messages

      first_state =
        State.reduce(first_message, scanned_state_with_info_operation,
          drive_index: 0,
          operation: :info
        )

      drive_after_first = Enum.find(first_state.system.drives, &(&1.index == 0))
      assert %State.InfoOperation{} = drive_after_first.operation
      assert %State.Progress{} = drive_after_first.operation.progress

      updated_state =
        Enum.reduce(remaining_messages, first_state, fn message, state ->
          State.reduce(message, state, drive_index: 0, operation: :info)
        end)

      drive_after = Enum.find(updated_state.system.drives, &(&1.index == 0))
      refute is_nil(drive_after)
      assert drive_after.status == :open
      assert drive_after.device_name == "/dev/sr0"
      assert drive_after.drive_name == drive_before.drive_name
      assert drive_after.disc == drive_before.disc
      assert drive_after.operation.progress.overall_task == "Scanning CD-ROM devices"
      assert drive_after.operation.progress.current_task == "Scanning CD-ROM devices"
      assert drive_after.operation.progress.current_progress == 0
      assert drive_after.operation.progress.total_progress == 0
      assert drive_after.operation.progress.max == 65_536
    end

    test "info progress messages fail fast when drive operation was not registered" do
      scan_fixture =
        File.read!(
          "test/support/files/makemkvcon_-r_--messages=-stdout_--progress=-stdout_info_disc_9999_open_drive.txt"
        )

      scanned_state =
        scan_fixture
        |> Parser.parse_output()
        |> Enum.reduce(State.new(), fn message, state ->
          State.reduce(message, state, drive_index: 9999, operation: :scan)
        end)

      assert_raise RuntimeError, ~r/info operation was not registered for drive 0/, fn ->
        State.reduce(
          %TotalProgressTitle{code: 5018, id: 0, name: "Scanning CD-ROM devices"},
          scanned_state,
          drive_index: 0,
          operation: :info
        )
      end
    end

    test "title info updates target the drive matching drive_index and store title metadata" do
      scanned_state = %State{
        system: %State.SystemScan{
          drives: [
            %State.Drive{index: 7, status: :open},
            %State.Drive{
              index: 0,
              status: :open,
              disc: %State.Disc{attributes: %{}, titles: %{}}
            }
          ]
        }
      }

      updated_state =
        scanned_state
        |> then(fn state ->
          State.reduce(
            %Jack.Ripper.Parser.Messages.TitleInformation{
              title: 0,
              id: 28,
              code: 0,
              value: "eng"
            },
            state,
            drive_index: 0,
            operation: :info
          )
        end)
        |> then(fn state ->
          State.reduce(
            %Jack.Ripper.Parser.Messages.TitleInformation{
              title: 0,
              id: 29,
              code: 0,
              value: "English"
            },
            state,
            drive_index: 0,
            operation: :info
          )
        end)
        |> then(fn state ->
          State.reduce(
            %Jack.Ripper.Parser.Messages.TitleInformation{
              title: 0,
              id: 30,
              code: 0,
              value: "Main feature"
            },
            state,
            drive_index: 0,
            operation: :info
          )
        end)

      drive_zero = State.get_drive_by_index(updated_state, 0)
      drive_seven = State.get_drive_by_index(updated_state, 7)

      assert drive_zero.disc.titles[0].language_code == "eng"
      assert drive_zero.disc.titles[0].language_name == "English"
      assert drive_zero.disc.titles[0].description == "Main feature"
      assert drive_seven.disc == nil
    end

    test "stream info stores sparse stream properties in attributes on the matching drive" do
      scanned_state = %State{
        system: %State.SystemScan{
          drives: [
            %State.Drive{index: 7, status: :open},
            %State.Drive{
              index: 0,
              status: :open,
              disc: %State.Disc{
                attributes: %{},
                titles: %{
                  0 => %State.Title{index: 0, attributes: %{}, streams: []}
                }
              }
            }
          ]
        }
      }

      updated_state =
        scanned_state
        |> then(fn state ->
          State.reduce(
            %Jack.Ripper.Parser.Messages.StreamInformation{
              title_index: 0,
              stream_index: 1,
              id: 13,
              code: 0,
              value: "192 Kb/s"
            },
            state,
            drive_index: 0,
            operation: :info
          )
        end)
        |> then(fn state ->
          State.reduce(
            %Jack.Ripper.Parser.Messages.StreamInformation{
              title_index: 0,
              stream_index: 1,
              id: 14,
              code: 0,
              value: "2"
            },
            state,
            drive_index: 0,
            operation: :info
          )
        end)
        |> then(fn state ->
          State.reduce(
            %Jack.Ripper.Parser.Messages.StreamInformation{
              title_index: 0,
              stream_index: 1,
              id: 17,
              code: 0,
              value: "48000"
            },
            state,
            drive_index: 0,
            operation: :info
          )
        end)
        |> then(fn state ->
          State.reduce(
            %Jack.Ripper.Parser.Messages.StreamInformation{
              title_index: 0,
              stream_index: 1,
              id: 18,
              code: 0,
              value: "24"
            },
            state,
            drive_index: 0,
            operation: :info
          )
        end)

      drive_zero = State.get_drive_by_index(updated_state, 0)
      drive_seven = State.get_drive_by_index(updated_state, 7)
      stream = hd(drive_zero.disc.titles[0].streams)

      assert stream.attributes[:bitrate] == "192 Kb/s"
      assert stream.attributes[:channel_count] == 2
      assert stream.attributes[:sample_rate] == 48_000
      assert stream.attributes[:bit_depth] == 24
      assert drive_seven.disc == nil
    end

    test "attribute bags use atom keys consistently" do
      scanned_state = %State{
        system: %State.SystemScan{
          drives: [
            %State.Drive{
              index: 0,
              status: :open,
              disc: %State.Disc{
                attributes: %{},
                titles: %{0 => %State.Title{index: 0, attributes: %{}, streams: []}}
              }
            }
          ]
        }
      }

      updated_state =
        scanned_state
        |> then(fn state ->
          State.reduce(
            %Jack.Ripper.Parser.Messages.DiscInformation{id: 30, code: 0, value: "Alt disc name"},
            state,
            drive_index: 0,
            operation: :info
          )
        end)
        |> then(fn state ->
          State.reduce(
            %Jack.Ripper.Parser.Messages.TitleInformation{title: 0, id: 8, code: 0, value: "12"},
            state,
            drive_index: 0,
            operation: :info
          )
        end)
        |> then(fn state ->
          State.reduce(
            %Jack.Ripper.Parser.Messages.StreamInformation{
              title_index: 0,
              stream_index: 1,
              id: 40,
              code: 0,
              value: "stereo"
            },
            state,
            drive_index: 0,
            operation: :info
          )
        end)

      drive_zero = State.get_drive_by_index(updated_state, 0)
      title_zero = drive_zero.disc.titles[0]
      stream = hd(title_zero.streams)

      assert drive_zero.disc.attributes[:disc_name_alt] == "Alt disc name"
      assert title_zero.attributes[:chapter_count] == "12"
      assert stream.attributes[:channel_layout_alt] == "stereo"
      refute Enum.any?(Map.keys(drive_zero.disc.attributes), &is_binary/1)
      refute Enum.any?(Map.keys(title_zero.attributes), &is_binary/1)
      refute Enum.any?(Map.keys(stream.attributes), &is_binary/1)
    end

    defp attach_info_operation(drives, drive_index) do
      Enum.map(drives, fn drive ->
        if drive.index == drive_index do
          %{drive | operation: %State.InfoOperation{progress: %State.Progress{}}}
        else
          drive
        end
      end)
    end
  end
end
