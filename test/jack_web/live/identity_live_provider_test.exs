defmodule JackWeb.IdentityLiveProviderTest do
  use JackWeb.ConnCase

  import Jack.MediaFixtures
  import Phoenix.LiveViewTest

  alias Jack.Media
  alias Jack.TestSupport.ApplicationEnv

  setup :register_and_log_in_user

  test "locks selected identity from the confirm form", %{conn: conn, scope: scope} do
    rip = rip_fixture(scope)

    ApplicationEnv.put(:jack, :media_identity_providers, [
      Jack.MediaIdentity.TestTvdbProvider
    ])

    {:ok, lv, _html} =
      conn
      |> live(~p"/ripper/identify?type=new_rip&id=#{rip.id}")

    assert has_element?(lv, "#identity-filename-form")
    assert has_element?(lv, "#identity-desired-filename")

    lv
    |> form("#identity-filename-form", %{
      "filename" => %{"desired_filename" => "The Matrix (1999)"}
    })
    |> render_submit()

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
    assert updated.desired_filename == "The Matrix (1999)"
  end
end
