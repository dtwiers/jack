defmodule JackWeb.IdentityLiveTest do
  use JackWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Jack.MediaFixtures

  setup :register_and_log_in_user

  describe "unauthenticated access" do
    test "redirects from /ripper/identify", %{conn: _conn} do
      conn = build_conn()
      {:error, redirect} = live(conn, ~p"/ripper/identify?type=new_rip&id=1")
      assert {:redirect, %{to: path}} = redirect
      assert path == ~p"/users/log-in"
    end
  end

  describe "authenticated access" do
    test "renders target card for /ripper/identify with valid rip", %{conn: conn, scope: scope} do
      rip =
        rip_fixture(scope, %{
          disc_name: "Example Disc",
          title_name: "Main Feature",
          title_index: 2
        })

      {:ok, lv, _html} =
        conn
        |> live(~p"/ripper/identify?type=new_rip&id=#{rip.id}")

      assert has_element?(lv, "#identity-target-card")
      assert has_element?(lv, "#identity-target-title", "Main Feature")
      assert has_element?(lv, "#identity-target-context", "Disc: Example Disc · Title index 2")
    end

    test "redirects with error for invalid rip id", %{conn: conn} do
      {:error, redirect} = live(conn, ~p"/ripper/identify?type=new_rip&id=999999")

      assert {:live_redirect, %{to: path, flash: flash}} = redirect
      assert path == ~p"/rips"
      assert %{"error" => error} = flash
      assert error =~ "Could not identify"
    end
  end

  describe "search and results" do
    test "search form renders with default query from rip", %{conn: conn, scope: scope} do
      rip = rip_fixture(scope, %{title_name: "The Matrix"})

      {:ok, lv, _html} =
        conn
        |> live(~p"/ripper/identify?type=new_rip&id=#{rip.id}")

      assert has_element?(lv, "#identity-search-form")
      assert has_element?(lv, "#identity-search-submit")
      assert has_element?(lv, "#identity-query[value='The Matrix']")
      assert has_element?(lv, "#identity-media-kind option[selected][value='any']")
      assert has_element?(lv, "#identity-media-kind option[value='movie']", "Movie")
    end
  end

  describe "manual override" do
    test "updates rip identity without provider calls", %{conn: conn, scope: scope} do
      rip = rip_fixture(scope)

      {:ok, lv, _html} =
        conn
        |> live(~p"/ripper/identify?type=new_rip&id=#{rip.id}")

      assert has_element?(lv, "#identity-filename-form")

      lv
      |> form("#identity-filename-form", %{
        "filename" => %{"desired_filename" => "The Matrix (1999)"}
      })
      |> render_submit()

      assert Jack.Media.get_rip!(scope, rip.id).desired_filename == "The Matrix (1999)"
      assert is_nil(Jack.Media.get_rip!(scope, rip.id).identity_source)

      lv
      |> element("#identity-manual-form")
      |> render_submit(%{
        "manual" => %{
          "source" => "imdb",
          "source_id" => "tt1234567",
          "media_kind" => "movie",
          "content_kind" => "movie",
          "season_number" => "",
          "episode_number" => ""
        }
      })

      render(lv)
      assert Jack.Media.get_rip!(scope, rip.id).desired_filename == "The Matrix (1999)"
      assert has_element?(lv, "#identity-current-lock")
    end
  end
end
