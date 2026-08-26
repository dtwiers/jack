defmodule JackWeb.DiscDetailLiveTest do
  use JackWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Jack.MasterStatus
  alias Jack.Ripper.Operation
  alias Jack.Ripper.Parser.Messages.DriveScanMessage
  alias Jack.TestSupport.MasterStatus, as: MasterStatusSupport

  setup :register_and_log_in_user
  setup :isolate_master_status

  test "disables title scanning while the drive has an active info operation", %{conn: conn} do
    MasterStatus.ripper_log_message(%DriveScanMessage{
      index: 0,
      status: :open,
      flags: 12,
      disc_type: :blu_ray,
      device_name: "/dev/sr0",
      drive_name: "Example Drive",
      disc_name: "Example Disc"
    })

    MasterStatus.register_ripper_operation(%Operation{
      id: make_ref(),
      kind: :info,
      drive_index: 0,
      owner_pid: self()
    })

    assert %MasterStatus{} = MasterStatus.get_state()

    {:ok, view, _html} = live(conn, ~p"/ripper/0")

    assert has_element?(view, "#scan-for-titles[disabled]")
    assert has_element?(view, "#scan-for-titles.btn-disabled")
  end

  defp isolate_master_status(_context) do
    MasterStatusSupport.setup_isolated_master_status()
  end
end
