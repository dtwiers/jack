defmodule JackWeb.RipperLiveTest do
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

      stub(Jack.Makemkvcon.ExecutorMock, :scan, fn _opts ->
        Output.accumulate_state(scan_output)
      end)

      {:ok, lv, _html} = live(conn, ~p"/ripper")
      render_hook(lv, "scan_drives", %{})
      Process.sleep(10)

      html = render(lv)
      assert html =~ "TESTDISC"
      assert html =~ "BD-RE Drive"
    end

    test "filters out not_attached drives", %{conn: conn} do
      scan_output = """
      DRV:0,2,999,12,"Drive 1","DISC1","/dev/sr0"
      DRV:1,256,999,0,"","",""
      TCOUNT:0
      """

      stub(Jack.Makemkvcon.ExecutorMock, :scan, fn _opts ->
        Output.accumulate_state(scan_output)
      end)

      {:ok, lv, _html} = live(conn, ~p"/ripper")
      render_hook(lv, "scan_drives", %{})
      Process.sleep(10)

      html = render(lv)
      assert html =~ "DISC1"
      refute html =~ "Unknown Drive"
    end

    test "shows scan progress details in status bar", %{conn: conn} do
      DriveManager.reset()
      {:ok, lv, _html} = live(conn, ~p"/ripper")

      send(lv.pid, {
        :state_updated,
        %{
          drives: %{},
          disc: nil,
          loading_drive: nil,
          loading_progress: nil,
          selected_drive: nil,
          scanning: true,
          scanning_progress: %{
            current_item_name: "Reading drive metadata",
            operation_name: "Scanning drives",
            title_progress: 42.0,
            total_progress: 42.0
          }
        }
      })

      Process.sleep(10)

      html = render(lv)

      assert html =~ "Reading drive metadata"
      assert html =~ "Scanning drives"
      assert html =~ "42.0%"
    end
  end

  describe "RipperLive drive selection" do
    test "selecting drive loads disc info", %{conn: conn} do
      scan_output = """
      DRV:0,2,999,12,"BD-RE Drive","TESTDISC","/dev/sr0"
      TCOUNT:0
      """

      disc_output = """
      DRV:0,2,999,12,"BD-RE Drive","TESTDISC","/dev/sr0"
      TCOUNT:1
      CINFO:2,0,"Test Disc"
      TINFO:0,2,0,"Main Title"
      TINFO:0,9,0,"1:30:00"
      TINFO:0,11,0,"5000000000"
      """

      stub(Jack.Makemkvcon.ExecutorMock, :scan, fn _opts ->
        Output.accumulate_state(scan_output)
      end)

      {:ok, lv, _html} = live(conn, ~p"/ripper")
      render_hook(lv, "scan_drives", %{})
      Process.sleep(10)
      html = render(lv)

      assert html =~ "TESTDISC"

      stub(Jack.Makemkvcon.ExecutorMock, :info, fn 0, _opts ->
        Output.accumulate_state(disc_output)
      end)

      lv
      |> element("div[phx-click='select_drive']")
      |> render_click()

      Process.sleep(10)
      html = render(lv)
      assert html =~ "View Details"
    end

    test "shows View Details link when drive is selected with disc", %{conn: conn} do
      scan_output = """
      DRV:0,2,999,12,"BD-RE Drive","TESTDISC","/dev/sr0"
      TCOUNT:0
      """

      disc_output = """
      DRV:0,2,999,12,"BD-RE Drive","TESTDISC","/dev/sr0"
      TCOUNT:1
      CINFO:2,0,"Test Disc"
      TINFO:0,2,0,"Main Title"
      TINFO:0,11,0,"5000000000"
      """

      stub(Jack.Makemkvcon.ExecutorMock, :scan, fn _opts ->
        Output.accumulate_state(scan_output)
      end)

      {:ok, lv, _html} = live(conn, ~p"/ripper")
      render_hook(lv, "scan_drives", %{})
      Process.sleep(10)
      html = render(lv)

      assert html =~ "TESTDISC"

      stub(Jack.Makemkvcon.ExecutorMock, :info, fn 0, _opts ->
        Output.accumulate_state(disc_output)
      end)

      lv
      |> element("div[phx-click='select_drive']")
      |> render_click()

      Process.sleep(10)
      html = render(lv)
      assert html =~ "View Details"
      assert html =~ ~p"/ripper/0"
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
