defmodule JackWeb.HomeLiveTest do
  use JackWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Jack.MediaFixtures

  describe "guest landing" do
    test "renders public landing page and auth actions", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#home-guest")
      assert has_element?(view, "#home-login-link[href='/users/log-in']")
      assert has_element?(view, "#home-register-link[href='/users/register']")
      refute has_element?(view, "#home-dashboard")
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
      assert has_element?(view, "a[href='/ripper']")
      assert has_element?(view, "a[href='/rips']")
      refute has_element?(view, "#home-guest")
    end

    test "renders scoped rip stats and recent database entries", %{conn: conn, scope: scope} do
      completed = rip_fixture(scope, %{disc_name: "Complete Disc", status: :completed})
      failed = rip_fixture(scope, %{disc_name: "Failed Disc", status: :failed})
      ripping = rip_fixture(scope, %{disc_name: "Active Disc", status: :ripping})

      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "#dashboard-rip-#{completed.id}[href='/rips/#{completed.id}']")
      assert has_element?(view, "#dashboard-rip-#{failed.id}[href='/rips/#{failed.id}']")
      assert has_element?(view, "#dashboard-rip-#{ripping.id}[href='/rips/#{ripping.id}']")
      assert render(view) =~ "Complete Disc"
      assert render(view) =~ "Failed Disc"
      assert render(view) =~ "Active Disc"
    end
  end

  describe "navbar" do
    test "renders guest navigation", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert has_element?(view, "header a[href='/users/log-in']")
      assert has_element?(view, "header a[href='/users/register']")
      refute has_element?(view, "header a[href='/users/settings']")
    end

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
      {:ok, _view, html} = live(conn, ~p"/ripper")

      assert html =~ "Ripping Console"
    end
  end
end
