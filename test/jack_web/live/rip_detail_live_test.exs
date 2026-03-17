defmodule JackWeb.RipDetailLiveTest do
  use JackWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Jack.AccountsFixtures
  import Jack.MediaFixtures

  alias Jack.Accounts.Scope

  setup do
    user = user_fixture()
    conn = log_in_user(build_conn(), user)
    {:ok, conn: conn, scope: Scope.for_user(user)}
  end

  test "renders detail page with playback when file exists", %{conn: conn, scope: scope} do
    output_dir = Path.join(System.tmp_dir!(), "rip_detail_#{System.unique_integer([:positive])}")
    File.mkdir_p!(output_dir)
    file_path = Path.join(output_dir, "movie.mkv")
    File.write!(file_path, "test")

    rip =
      rip_fixture(scope, %{
        disc_name: "Planet Earth",
        title_name: "Main Feature",
        output_path: output_dir,
        file_path: file_path,
        status: :completed
      })

    {:ok, lv, _html} = live(conn, ~p"/rips/#{rip.id}")

    assert has_element?(lv, "#rip-video-player")
    assert render(lv) =~ "Main Feature"
    assert render(lv) =~ "/rips/#{rip.id}/video"
  end

  test "deletes rip from detail page when file removal succeeds", %{conn: conn, scope: scope} do
    output_dir = Path.join(System.tmp_dir!(), "rip_delete_#{System.unique_integer([:positive])}")
    File.mkdir_p!(output_dir)
    file_path = Path.join(output_dir, "movie.mkv")
    File.write!(file_path, "test")

    rip = rip_fixture(scope, %{output_path: output_dir, file_path: file_path, status: :completed})

    {:ok, lv, _html} = live(conn, ~p"/rips/#{rip.id}")

    lv |> element("#rip-detail-delete") |> render_click()
    lv |> element("#confirm-delete-rip") |> render_click()

    assert_redirect(lv, ~p"/rips")
  end
end
