defmodule Jack.Makemkvcon.DriveManagerTest do
  use Jack.DataCase, async: false

  import Mox

  alias Jack.Makemkvcon.{DriveManager, State}

  setup :set_mox_global

  setup do
    DriveManager.reset()
    :ok
  end

  describe "scan_drives/0" do
    setup :verify_on_exit!

    test "handles State struct returned from executor" do
      state = %State{
        operation: %State.Operation{phase: :idle, command: :info},
        drives: %{
          0 => %State.Drive{
            index: 0,
            status: :closed,
            disc_type: :blu_ray,
            device_name: "/dev/sr0",
            drive_name: "BD-RE Test Drive",
            disc_name: "TEST_DISC"
          }
        }
      }

      stub(Jack.Makemkvcon.ExecutorMock, :scan, fn _opts -> state end)

      DriveManager.scan_drives()

      Process.sleep(100)

      result = DriveManager.get_state()
      assert result.scanning == false
      assert result.drives[0].disc_name == "TEST_DISC"
    end

    test "broadcasts scan progress updates" do
      DriveManager.reset()
      parent = self()

      stub(Jack.Makemkvcon.ExecutorMock, :scan, fn opts ->
        callback = Keyword.fetch!(opts, :callback)

        send(parent, :scan_started)

        callback.({
          :progress,
          %State{
            operation: %State.Operation{phase: :scanning, command: :info},
            progress: %State.Progress{
              total: %State.ProgressTask{id: 0, name: "Scanning drives"},
              current: %State.ProgressTask{id: 0, name: "Reading drive metadata"},
              values: %{current: 25, total: 80, max: 100}
            }
          },
          %Jack.Makemkvcon.Messages.ProgressBarValues{current: 25, total: 80, max: 100}
        })

        %State{operation: %State.Operation{phase: :completed, command: :info}, drives: %{}}
      end)

      DriveManager.subscribe()
      DriveManager.scan_drives()

      assert_receive :scan_started
      assert_receive {:state_updated, %{scanning_progress: %{total_progress: 80.0} = progress}}
      assert progress.title_progress == 25.0
      assert progress.total_progress == 80.0
      assert progress.operation_name == "Scanning drives"
      assert progress.current_item_name == "Reading drive metadata"
    end
  end

  describe "load_disc/1" do
    setup :verify_on_exit!

    test "broadcasts loading progress updates" do
      DriveManager.reset()

      base_state = %State{
        operation: %State.Operation{phase: :idle, command: :info},
        drives: %{
          0 => %State.Drive{
            index: 0,
            status: :closed,
            disc_type: :blu_ray,
            device_name: "/dev/sr0",
            drive_name: "BD-RE Test Drive",
            disc_name: "TEST_DISC"
          }
        }
      }

      DriveManager.subscribe()

      stub(Jack.Makemkvcon.ExecutorMock, :scan, fn _opts -> base_state end)

      DriveManager.scan_drives()
      Process.sleep(20)

      stub(Jack.Makemkvcon.ExecutorMock, :info, fn 0, opts ->
        callback = Keyword.fetch!(opts, :callback)

        callback.({
          :progress,
          %State{
            operation: %State.Operation{phase: :opening, command: :info},
            progress: %State.Progress{
              total: %State.ProgressTask{id: 0, name: "Opening disc"},
              current: %State.ProgressTask{id: 0, name: "Analyzing titles"},
              values: %{current: 60, total: 20, max: 100}
            }
          },
          %Jack.Makemkvcon.Messages.ProgressBarValues{current: 60, total: 20, max: 100}
        })

        %State{
          operation: %State.Operation{phase: :completed, command: :info},
          drives: base_state.drives
        }
      end)

      DriveManager.load_disc(0)

      assert_receive {:state_updated, %{loading_progress: %{total_progress: 20.0} = progress}}
      assert progress.title_progress == 60.0
      assert progress.operation_name == "Opening disc"
      assert progress.current_item_name == "Analyzing titles"
    end
  end
end
