defmodule JackWeb.IdentityLiveTest do
  use JackWeb.ConnCase

  import Phoenix.LiveViewTest
  import Jack.MediaFixtures

  alias Jack.Media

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
      rip = rip_fixture(scope)

      {:ok, lv, _html} =
        conn
        |> live(~p"/ripper/identify?type=new_rip&id=#{rip.id}")

      assert has_element?(lv, "#identity-target-card")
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

      lv |> element("button[phx-click=\"toggle_manual\"]") |> render_click()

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
      assert has_element?(lv, "#identity-current-lock")
    end
  end

  describe "confirm identity" do
    test "locks selected identity from the confirm form", %{conn: conn, scope: scope} do
      rip = rip_fixture(scope)
      previous_providers = Application.get_env(:jack, :media_identity_providers)
      Application.put_env(:jack, :media_identity_providers, [Jack.MediaIdentity.TestTvdbProvider])
      on_exit(fn -> Application.put_env(:jack, :media_identity_providers, previous_providers) end)

      {:ok, lv, _html} =
        conn
        |> live(~p"/ripper/identify?type=new_rip&id=#{rip.id}")

      render_click(lv, "select_result", %{
        "source" => "tvdb",
        "source-id" => "883",
        "media-kind" => "movie"
      })

      render_async(lv)
      assert has_element?(lv, "#identity-confirm-form")

      lv
      |> form("#identity-confirm-form", %{
        "identity" => %{
          "content_kind" => "movie",
          "season_number" => "",
          "episode_number" => "",
          "part_number" => "",
          "part_count" => "",
          "extra_kind" => "",
          "extra_title" => ""
        }
      })
      |> render_submit()

      updated = Media.get_rip!(scope, rip.id)
      assert updated.identity_source == :tvdb
      assert updated.identity_source_id == "883"
    end
  end
end
