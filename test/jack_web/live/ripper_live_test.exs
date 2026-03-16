defmodule JackWeb.RipperLiveTest do
  use JackWeb.ConnCase, async: false
  import Mox

  import Phoenix.LiveViewTest
  import Jack.AccountsFixtures

  alias Jack.Makemkvcon.{DriveManager, Output}

  setup :set_mox_global
  setup :verify_on_exit!

  setup do
    DriveManager.reset()
    user = user_fixture()
    conn = log_in_user(build_conn(), user)
    {:ok, conn: conn}
  end

  describe "RipperLive" do
    test "renders initial state with no drives", %{conn: conn} do
      {:ok, _lv, html} = live(conn, ~p"/ripper")

      assert html =~ "Disc Ripper"
      assert html =~ "No drives detected"
      assert html =~ "Scan Drives"
    end
  end

  describe "RipperLive scanning" do
    test "shows drives after scan completes", %{conn: conn} do
      scan_output = """
      DRV:0,2,999,12,"BD-RE Drive","TESTDISC","/dev/sr0"
      TCOUNT:1
      CINFO:1,6209,"Blu-ray disc"
      CINFO:2,0,"Test Disc"
      """

      stub(Jack.Makemkvcon.ExecutorMock, :info, fn 9999, [] -> scan_output end)

      {:ok, lv, _html} = live(conn, ~p"/ripper")
      render_hook(lv, "scan_drives", %{})

      html = render_async(lv, 1000)
      assert html =~ "TESTDISC"
      assert html =~ "BD-RE Drive"
    end

    test "filters out not_attached drives", %{conn: conn} do
      scan_output = """
      DRV:0,2,999,12,"Drive 1","DISC1","/dev/sr0"
      DRV:1,256,999,0,"","",""
      TCOUNT:0
      """

      stub(Jack.Makemkvcon.ExecutorMock, :info, fn 9999, [] -> scan_output end)

      {:ok, lv, _html} = live(conn, ~p"/ripper")
      render_hook(lv, "scan_drives", %{})

      html = render_async(lv, 1000)
      assert html =~ "DISC1"
      refute html =~ "Unknown Drive"
    end
  end

  describe "RipperLive disc info" do
    test "selecting drive loads disc info", %{conn: conn} do
      scan_output = """
      DRV:0,2,999,12,"BD-RE Drive","TESTDISC","/dev/sr0"
      TCOUNT:2
      CINFO:2,0,"Test Disc"
      """

      disc_output = """
      DRV:0,2,999,12,"BD-RE Drive","TESTDISC","/dev/sr0"
      TCOUNT:2
      CINFO:2,0,"Test Disc"
      TINFO:0,2,0,"Main Title"
      TINFO:0,9,0,"1:30:00"
      TINFO:0,11,0,"5000000000"
      """

      stub(Jack.Makemkvcon.ExecutorMock, :info, fn 9999, [] -> scan_output end)

      {:ok, lv, _html} = live(conn, ~p"/ripper")
      render_hook(lv, "scan_drives", %{})
      render_async(lv, 1000)

      stub(Jack.Makemkvcon.ExecutorMock, :info, fn 0, [] -> disc_output end)

      lv
      |> element("[phx-click='select_drive'][phx-value-index='0']")
      |> render_click()

      html = render_async(lv, 1000)
      assert html =~ "Main Title"
      assert html =~ "1:30:00"
    end

    test "clicking same drive twice uses cache", %{conn: conn} do
      scan_output = """
      DRV:0,2,999,12,"BD-RE Drive","TESTDISC","/dev/sr0"
      TCOUNT:2
      CINFO:2,0,"Test Disc"
      """

      disc_output = """
      DRV:0,2,999,12,"BD-RE Drive","TESTDISC","/dev/sr0"
      TCOUNT:2
      CINFO:2,0,"Test Disc"
      TINFO:0,2,0,"Main Title"
      """

      stub(Jack.Makemkvcon.ExecutorMock, :info, fn 9999, [] -> scan_output end)

      {:ok, lv, _html} = live(conn, ~p"/ripper")
      render_hook(lv, "scan_drives", %{})
      render_async(lv, 1000)

      stub(Jack.Makemkvcon.ExecutorMock, :info, fn 0, [] -> disc_output end)

      lv
      |> element("[phx-click='select_drive'][phx-value-index='0']")
      |> render_click()

      render_async(lv, 1000)

      lv
      |> element("[phx-click='select_drive'][phx-value-index='0']")
      |> render_click()

      html = render(lv)
      assert html =~ "Main Title"
    end
  end

  describe "state accumulation" do
    test "parse_drive_output" do
      output = """
      DRV:0,2,999,12,"BD-RE HL-DT-ST BD-RE BU40N","SUPERMAN","/dev/sr0"
      TCOUNT:2
      CINFO:2,0,"Test Movie"
      TINFO:0,2,0,"Title One"
      TINFO:0,9,0,"1:30:00"
      TINFO:1,2,0,"Title Two"
      """

      state = Output.accumulate_state(output)

      assert map_size(state.drives) == 1
      assert state.disc.disc_name == "Test Movie"
      assert map_size(state.disc.titles) == 2
      assert state.disc.titles[0].name == "Title One"
      assert state.disc.titles[0].duration == "1:30:00"
    end

    test "parse_scan_output" do
      output = """
      DRV:0,2,999,12,"Drive 1","DISC1","/dev/sr0"
      DRV:1,0,999,12,"Drive 2","","/dev/sr1"
      DRV:2,256,999,0,"","",""
      """

      state = Output.accumulate_state(output)

      assert map_size(state.drives) == 3
      assert state.drives[0].disc_name == "DISC1"
      assert state.drives[0].status == :closed
      assert state.drives[1].status == :empty
      assert state.drives[2].status == :not_attached
    end
  end
end
