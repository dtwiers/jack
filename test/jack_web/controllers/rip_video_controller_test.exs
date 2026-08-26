defmodule JackWeb.RipVideoControllerTest do
  use JackWeb.ConnCase, async: false

  import Jack.AccountsFixtures
  import Jack.MediaFixtures

  alias Jack.Accounts.Scope
  alias Jack.Media.Rip
  alias Jack.Ripper.Staging
  alias Jack.TestSupport.ApplicationEnv

  test "serves a validated contained rip video to an authenticated user" do
    user = user_fixture()
    scope = Scope.for_user(user)
    root = Path.join(System.tmp_dir!(), "rip_video_#{System.unique_integer([:positive])}")
    File.mkdir_p!(root)
    ApplicationEnv.put(:jack, :rip, staging_root: root)
    ExUnit.Callbacks.on_exit(fn -> File.rm_rf(root) end)

    rip = rip_fixture(scope, %{status: :completed})
    assert {:ok, output_dir} = Staging.prepare_attempt(rip.id, 1)
    file_path = Path.join(output_dir, "movie.mkv")
    File.write!(file_path, "test")

    {:ok, rip} = Jack.Repo.update(Rip.lifecycle_changeset(rip, %{file_path: file_path}))
    conn = log_in_user(build_conn(), user)
    conn = get(conn, ~p"/rips/#{rip.id}/video")

    assert response(conn, 200)
  end

  test "redirects to the rip when no playable file is available" do
    user = user_fixture()
    scope = Scope.for_user(user)
    rip = rip_fixture(scope, %{status: :completed})

    conn =
      build_conn()
      |> log_in_user(user)
      |> get(~p"/rips/#{rip.id}/video")

    assert redirected_to(conn) == ~p"/rips/#{rip.id}"
  end
end
