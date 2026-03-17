defmodule JackWeb.RipJobsLiveTest do
  use JackWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Jack.AccountsFixtures
  import Jack.MediaFixtures

  alias Jack.Accounts.Scope
  alias Jack.Makemkvcon.RipManager

  setup do
    RipManager.reset()
    user = user_fixture()
    conn = log_in_user(build_conn(), user)
    {:ok, conn: conn, scope: Scope.for_user(user)}
  end

  describe "RipJobsLive" do
    test "renders rip job cards and filters", %{conn: conn, scope: scope} do
      output_dir =
        Path.join(System.tmp_dir!(), "rip_jobs_live_#{System.unique_integer([:positive])}")

      File.mkdir_p!(output_dir)
      File.write!(Path.join(output_dir, "planet-earth.mkv"), "test")

      completed_rip =
        rip_fixture(scope, %{
          disc_name: "Planet Earth",
          title_name: "Main Feature",
          status: :completed,
          output_path: output_dir,
          file_path: Path.join(output_dir, "planet-earth.mkv"),
          runtime_seconds: 5420,
          encoding: "hevc",
          bit_depth: 10,
          hdr: true,
          resolution: "3840x2160",
          finished_at: ~U[2026-03-17 12:00:00Z],
          titles: %{count: 1}
        })

      failed_rip =
        rip_fixture(scope, %{
          disc_name: "Bonus Features",
          status: :failed,
          error_message: "rip failed",
          titles: %{count: 2}
        })

      {:ok, lv, _html} = live(conn, ~p"/rips")

      assert has_element?(lv, "#rip-jobs-filters")
      assert render(lv) =~ "Planet Earth"
      assert render(lv) =~ "Main Feature"
      assert render(lv) =~ "Bonus Features"
      assert render(lv) =~ "3840x2160"
      assert render(lv) =~ "10-bit"
      assert render(lv) =~ "File present"
      assert render(lv) =~ "File missing"
      refute has_element?(lv, "#rip-jobs-table")

      lv |> element("#rip-jobs-filter-completed") |> render_click()

      # Status bar shows all jobs, so check cards section specifically
      assert has_element?(lv, "#rip-job-card-#{completed_rip.id}")
      # Failed job should not appear in completed filter
      refute has_element?(lv, "#rip-job-card-#{failed_rip.id}")
    end

    test "links to detail page from a card", %{conn: conn, scope: scope} do
      rip = rip_fixture(scope, %{disc_name: "Planet Earth", title_name: "Title 1"})

      {:ok, lv, _html} = live(conn, ~p"/rips")

      assert has_element?(lv, "a[href='/rips/#{rip.id}']")
    end

    test "jobs nav is available in ripper layout", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/ripper")

      assert has_element?(lv, "a[href='/rips']")
    end

    test "shows empty state without rips", %{conn: conn} do
      {:ok, lv, _html} = live(conn, ~p"/rips")

      assert has_element?(lv, "#rip-jobs-empty")
      assert render(lv) =~ "No jobs in this view yet"
    end

    test "renders pending and cancelled states with fallback values", %{conn: conn, scope: scope} do
      pending_rip =
        rip_fixture(scope, %{
          disc_name: "Concert Disc",
          status: :pending,
          titles: %{count: 3}
        })

      cancelled_rip =
        rip_fixture(scope, %{
          disc_name: "Old Attempt",
          status: :cancelled,
          runtime_seconds: 90,
          hdr: false,
          titles: %{count: 1}
        })

      {:ok, lv, _html} = live(conn, ~p"/rips")

      html = render(lv)
      assert html =~ "Pending"
      assert html =~ "Cancelled"
      assert html =~ "In progress"
      assert html =~ "SDR"
      assert html =~ "File missing"

      lv |> element("#rip-jobs-filter-cancelled") |> render_click()
      # Status bar shows all jobs, so check cards section specifically
      assert has_element?(lv, "#rip-job-card-#{cancelled_rip.id}")
      # Pending job should not appear in cancelled filter
      refute has_element?(lv, "#rip-job-card-#{pending_rip.id}")
    end
  end
end
