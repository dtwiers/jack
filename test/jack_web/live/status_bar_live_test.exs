defmodule JackWeb.StatusBarLiveTest do
  use JackWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Jack.MasterStatus
  alias Jack.Ripper.Parser.Messages.Message

  setup :isolate_master_status

  defp isolate_master_status(_context) do
    Jack.TestSupport.MasterStatus.setup_isolated_master_status()
  end

  test "shows cancellation for an active drive scan", %{conn: conn} do
    MasterStatus.ripper_log_message(
      %Message{code: 1005, message: "Scan started", params: []},
      operation: :scan
    )

    assert %MasterStatus{ripper_state: %{system: %{status: :in_progress}}} =
             MasterStatus.get_state()

    {:ok, view, _html} = live_isolated(conn, JackWeb.StatusBarLive)

    assert has_element?(view, "#cancel-drive-operation")
  end
end
