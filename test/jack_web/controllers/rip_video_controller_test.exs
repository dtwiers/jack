defmodule JackWeb.RipVideoControllerTest do
  use JackWeb.ConnCase, async: false

  import Jack.AccountsFixtures
  import Jack.MediaFixtures

  alias Jack.Accounts.Scope

  test "serves the rip video for the owning user" do
    user = user_fixture()
    scope = Scope.for_user(user)
    output_dir = Path.join(System.tmp_dir!(), "rip_video_#{System.unique_integer([:positive])}")
    ExUnit.Callbacks.on_exit(fn -> File.rm_rf(output_dir) end)
    File.mkdir_p!(output_dir)
    file_path = Path.join(output_dir, "movie.mkv")
    File.write!(file_path, "test")

    rip = rip_fixture(scope, %{output_path: output_dir, file_path: file_path, status: :completed})
    conn = log_in_user(build_conn(), user)
    conn = get(conn, ~p"/rips/#{rip.id}/video")

    assert response(conn, 200)
  end
end
