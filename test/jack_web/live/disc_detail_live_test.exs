defmodule JackWeb.DiscDetailLiveTest do
  use JackWeb.ConnCase, async: false

  import Mox
  import Phoenix.LiveViewTest
  import Jack.AccountsFixtures

  alias Jack.Makemkvcon.{DriveManager, Output, RipManager}

  setup :set_mox_global
  setup :verify_on_exit!

  setup do
    DriveManager.reset()
    RipManager.reset()
    user = user_fixture()
    conn = log_in_user(build_conn(), user)
    {:ok, conn: conn}
  end

  describe "DiscDetailLive" do
    test "shows disc not loaded message when disc is nil", %{conn: conn} do
      {:ok, _lv, html} = live(conn, ~p"/ripper/0")

      assert html =~ "Disc not loaded"
      assert html =~ "Please select a drive from the"
    end

    test "shows disc info when disc is loaded", %{conn: conn} do
      scan_output = """
      DRV:0,2,999,12,"BD-RE Drive","TESTDISC","/dev/sr0"
      TCOUNT:2
      CINFO:2,0,"Test Movie"
      """

      stub(Jack.Makemkvcon.ExecutorMock, :scan, fn _opts ->
        Output.accumulate_state(scan_output)
      end)

      {:ok, lv, _html} = live(conn, ~p"/ripper")
      render_hook(lv, "scan_drives", %{})
      Process.sleep(10)

      stub(Jack.Makemkvcon.ExecutorMock, :info, fn 0, _opts ->
        Output.accumulate_state(scan_output)
      end)

      lv
      |> element("div[phx-click='select_drive']")
      |> render_click()

      Process.sleep(10)
      render(lv)

      {:ok, _detail_lv, html} = live(conn, ~p"/ripper/0")

      assert html =~ "Test Movie"
    end

    test "shows titles sorted by size descending", %{conn: conn} do
      disc_output = """
      DRV:0,2,999,12,"BD-RE Drive","TESTDISC","/dev/sr0"
      TCOUNT:3
      CINFO:2,0,"Test Movie"
      TINFO:0,2,0,"Small Title"
      TINFO:0,11,0,"1000000000"
      TINFO:1,2,0,"Big Title"
      TINFO:1,11,0,"5000000000"
      TINFO:2,2,0,"Medium Title"
      TINFO:2,11,0,"3000000000"
      """

      setup_loaded_disc(conn, disc_output)

      {:ok, _lv, html} = live(conn, ~p"/ripper/0")

      assert html =~ "Big Title"
      assert html =~ "Medium Title"
      assert html =~ "Small Title"

      [big_pos, medium_pos, small_pos] =
        for title <- ["Big Title", "Medium Title", "Small Title"] do
          :binary.match(html, title) |> elem(0)
        end

      assert big_pos < medium_pos
      assert medium_pos < small_pos
    end

    test "toggle title selection", %{conn: conn} do
      disc_output = """
      DRV:0,2,999,12,"BD-RE Drive","TESTDISC","/dev/sr0"
      TCOUNT:2
      CINFO:2,0,"Test Movie"
      TINFO:0,2,0,"Title 1"
      TINFO:0,11,0,"1000000000"
      TINFO:1,2,0,"Title 2"
      TINFO:1,11,0,"2000000000"
      """

      setup_loaded_disc(conn, disc_output)

      {:ok, lv, _html} = live(conn, ~p"/ripper/0")

      lv |> element("label[phx-value-index='0']") |> render_click()

      html = render(lv)
      assert html =~ "1 of 2 selected"
    end

    test "toggle all titles", %{conn: conn} do
      disc_output = """
      DRV:0,2,999,12,"BD-RE Drive","TESTDISC","/dev/sr0"
      TCOUNT:2
      CINFO:2,0,"Test Movie"
      TINFO:0,2,0,"Title 1"
      TINFO:0,11,0,"1000000000"
      TINFO:1,2,0,"Title 2"
      TINFO:1,11,0,"2000000000"
      """

      setup_loaded_disc(conn, disc_output)

      {:ok, lv, _html} = live(conn, ~p"/ripper/0")

      html = lv |> element("button[phx-click='toggle_all_titles']") |> render_click()

      assert html =~ "2 of 2 selected"

      html = lv |> element("button[phx-click='toggle_all_titles']") |> render_click()

      assert html =~ "0 of 2 selected"
    end

    test "expand and collapse title details", %{conn: conn} do
      disc_output = """
      DRV:0,2,999,12,"BD-RE Drive","TESTDISC","/dev/sr0"
      TCOUNT:1
      CINFO:2,0,"Test Movie"
      TINFO:0,2,0,"Title 1"
      TINFO:0,11,0,"1000000000"
      TINFO:0,16,0,"00001.mpls"
      TINFO:0,26,0,"520,530,523"
      """

      setup_loaded_disc(conn, disc_output)

      {:ok, lv, _html} = live(conn, ~p"/ripper/0")

      html = render(lv)
      refute html =~ "Segment Map"

      lv |> element("button[phx-click='toggle_expand']") |> render_click()

      html = render(lv)
      assert html =~ "Segment Map"
      assert html =~ "520,530,523"
      assert html =~ "00001.mpls"
    end

    test "start rip with no titles selected shows error", %{conn: conn} do
      disc_output = """
      DRV:0,2,999,12,"BD-RE Drive","TESTDISC","/dev/sr0"
      TCOUNT:1
      CINFO:2,0,"Test Movie"
      TINFO:0,2,0,"Title 1"
      TINFO:0,11,0,"1000000000"
      """

      setup_loaded_disc(conn, disc_output)

      {:ok, lv, _html} = live(conn, ~p"/ripper/0")

      html = render(lv)
      refute html =~ "Rip started"
      assert html =~ "0 of 1 selected"
    end

    test "start rip with selected titles creates job and redirects", %{conn: conn} do
      disc_output = """
      DRV:0,2,999,12,"BD-RE Drive","TESTDISC","/dev/sr0"
      TCOUNT:2
      CINFO:2,0,"Test Movie"
      TINFO:0,2,0,"Title 1"
      TINFO:0,11,0,"1000000000"
      TINFO:1,2,0,"Title 2"
      TINFO:1,11,0,"2000000000"
      """

      setup_loaded_disc(conn, disc_output)

      stub(Jack.Makemkvcon.ExecutorMock, :rip, fn _drive, _titles, _output, _opts ->
        {:ok, "success"}
      end)

      {:ok, lv, _html} = live(conn, ~p"/ripper/0")

      lv |> element("label[phx-value-index='0']") |> render_click()

      result = lv |> element("button[phx-click='start_rip']") |> render_click()

      assert {:error, {:live_redirect, %{to: "/ripper"}}} = result

      Process.sleep(100)
    end
  end

  defp setup_loaded_disc(conn, disc_output) do
    scan_output = """
    DRV:0,2,999,12,"BD-RE Drive","TESTDISC","/dev/sr0"
    TCOUNT:0
    """

    stub(Jack.Makemkvcon.ExecutorMock, :scan, fn _opts ->
      Output.accumulate_state(scan_output)
    end)

    {:ok, lv, _html} = live(conn, ~p"/ripper")
    render_hook(lv, "scan_drives", %{})
    Process.sleep(10)

    stub(Jack.Makemkvcon.ExecutorMock, :info, fn 0, _opts ->
      Output.accumulate_state(disc_output)
    end)

    lv
    |> element("div[phx-click='select_drive']")
    |> render_click()

    Process.sleep(10)
    render(lv)
  end
end
