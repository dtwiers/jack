defmodule JackWeb.StatusBarLiveTest do
  use JackWeb.ConnCase

  import Phoenix.LiveViewTest
  import Jack.MediaFixtures

  alias Jack.MasterStatus
  alias Jack.Media
  alias Jack.Ripper.Operation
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

  test "shows title scan status for an operation keyed by its ID", %{conn: conn} do
    MasterStatus.register_ripper_operation(%Operation{
      id: make_ref(),
      kind: :info,
      drive_index: 0,
      owner_pid: self()
    })

    assert %MasterStatus{active_ripper_operations: active_operations} = MasterStatus.get_state()
    assert map_size(active_operations) == 1

    {:ok, view, _html} = live_isolated(conn, JackWeb.StatusBarLive)

    assert has_element?(view, "#status-bar-drive-spinner")
    assert has_element?(view, "#cancel-drive-operation")
  end

  test "subscribes to global rip events and exposes the active rip controls", %{conn: conn} do
    %{conn: conn, scope: scope} = register_and_log_in_user(%{conn: conn})

    {:ok, view, _html} =
      live_isolated(conn, JackWeb.StatusBarLive, session: %{"current_scope" => scope})

    rip = rip_fixture(scope, %{status: :pending})

    view
    |> element("button[phx-value-panel='rip']")
    |> render_click()

    assert has_element?(view, "#status-bar-active-rip")
    assert has_element?(view, "#status-bar-rip-link[href='/rips/#{rip.id}']")
    assert has_element?(view, "#cancel-rip-from-status")

    view
    |> element("#cancel-rip-from-status")
    |> render_click()

    assert Media.get_rip!(scope, rip.id).status == :cancelled
  end

  test "links to the Rip attached to the active hardware operation", %{conn: conn} do
    %{conn: conn, scope: scope} = register_and_log_in_user(%{conn: conn})
    first = rip_fixture(scope, %{disc_name: "Physical Rip"})
    _queued = rip_fixture(scope, %{disc_name: "Newer Queued Rip"})

    MasterStatus.register_ripper_operation(%Operation{
      id: make_ref(),
      kind: :rip,
      drive_index: 0,
      owner_pid: self(),
      rip_id: first.id
    })

    {:ok, view, _html} =
      live_isolated(conn, JackWeb.StatusBarLive, session: %{"current_scope" => scope})

    view
    |> element("button[phx-value-panel='rip']")
    |> render_click()

    assert has_element?(view, "#status-bar-rip-link[href='/rips/#{first.id}']")
  end

  test "formats integer and float progress percentages" do
    assert JackWeb.StatusBarLive.format_pct_display(42) == "42"
    assert JackWeb.StatusBarLive.format_pct_display(42.4) == "42"
    assert JackWeb.StatusBarLive.format_pct_display(nil) == ""
  end
end
