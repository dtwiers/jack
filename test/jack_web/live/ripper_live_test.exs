defmodule JackWeb.RipperLiveTest do
  use JackWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Jack.MasterStatus
  alias Jack.TestSupport.MasterStatus, as: MasterStatusSupport

  setup :register_and_log_in_user
  setup :isolate_master_status

  test "shows a scan launch failure", %{conn: conn} do
    MasterStatus.fail_ripper_operation(:scan, :enoent)

    assert %MasterStatus{ripper_state: %{system: %{status: :error}}} = MasterStatus.get_state()

    {:ok, view, _html} = live(conn, ~p"/ripper")

    assert has_element?(view, "#ripper-scan-error")
  end

  defp isolate_master_status(_context) do
    MasterStatusSupport.setup_isolated_master_status()
  end
end
