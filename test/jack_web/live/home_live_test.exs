defmodule JackWeb.HomeLiveTest do
  use JackWeb.ConnCase

  import Phoenix.LiveViewTest
  import Jack.MediaFixtures

  alias Jack.Media.Ripping
  alias Jack.TestSupport.MasterStatus

  setup :isolate_master_status

  defp isolate_master_status(_context) do
    MasterStatus.setup_isolated_master_status()
  end

  describe "guest access" do
    test "redirects to login and records the return path", %{conn: conn} do
      conn = get(conn, ~p"/")

      assert redirected_to(conn) == ~p"/users/log-in"
      assert get_session(conn, :user_return_to) == "/"
    end
  end

  describe "signed-in dashboard" do
    setup :register_and_log_in_user

    test "renders operational cards and route links", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#home-dashboard")
      assert has_element?(view, "#dashboard-drive-card")
      assert has_element?(view, "#dashboard-encode-card")
      assert has_element?(view, "#dashboard-rip-stats")
      assert has_element?(view, "#dashboard-drive-card progress[value='0']")
      assert has_element?(view, "#status-bar")
      assert has_element?(view, "a[href='/ripper']")
      assert has_element?(view, "a[href='/rips']")
    end

    test "renders scoped rip stats and recent database entries", %{conn: conn, scope: scope} do
      completed = rip_fixture(scope, %{disc_name: "Complete Disc", status: :completed})
      failed = rip_fixture(scope, %{disc_name: "Failed Disc", status: :failed})
      ripping = rip_fixture(scope, %{disc_name: "Active Disc", status: :ripping})

      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#dashboard-rip-#{completed.id}[href='/rips/#{completed.id}']")
      assert has_element?(view, "#dashboard-rip-#{failed.id}[href='/rips/#{failed.id}']")
      assert has_element?(view, "#dashboard-rip-#{ripping.id}[href='/rips/#{ripping.id}']")
      assert has_element?(view, "#dashboard-rip-#{completed.id}", "Complete Disc")
      assert has_element?(view, "#dashboard-rip-#{failed.id}", "Failed Disc")
      assert has_element?(view, "#dashboard-rip-#{ripping.id}", "Active Disc")
    end

    test "updates durable task, progress, and attempt details from rip events", %{
      conn: conn,
      scope: scope
    } do
      {:ok, view, _html} = live(conn, ~p"/")
      rip = rip_fixture(scope, %{disc_name: "Progress Disc"})
      assert {:ok, _attempt} = Ripping.begin_attempt(rip.id, "/tmp/rip-#{rip.id}/attempt-1")

      assert {:ok, _rip} =
               Ripping.record_progress(rip.id, %{
                 overall_progress_percent: 24,
                 current_task: "Reading title"
               })

      assert has_element?(view, "#dashboard-rip-#{rip.id}")
      assert has_element?(view, "#dashboard-rip-activity-#{rip.id}", "Reading title - Attempt 1")
      assert has_element?(view, "#dashboard-rip-progress-#{rip.id}", "24%")
    end
  end

  describe "navbar" do
    test "renders signed-in app navigation", %{conn: conn} do
      %{conn: conn} = register_and_log_in_user(%{conn: conn})
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "header a[href='/']")
      assert has_element?(view, "header a[href='/ripper']")
      assert has_element?(view, "header a[href='/rips']")
      assert has_element?(view, "header a[href='/users/settings']")
      assert has_element?(view, "header a[href='/users/log-out']")
    end

    test "uses ripping console language on ripper routes", %{conn: conn} do
      %{conn: conn} = register_and_log_in_user(%{conn: conn})
      {:ok, view, _html} = live(conn, ~p"/ripper")

      assert has_element?(view, "#app-console-label", "Ripping Console")
    end
  end
end
