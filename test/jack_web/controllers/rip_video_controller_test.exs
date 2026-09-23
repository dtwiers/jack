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
    assert get_resp_header(conn, "accept-ranges") == ["bytes"]
  end

  test "serves a partial response for a byte range request" do
    %{conn: conn, rip: rip} = completed_rip_fixture("0123456789")

    conn = Plug.Conn.put_req_header(conn, "range", "bytes=2-5") |> get(~p"/rips/#{rip.id}/video")

    assert response(conn, 206) == "2345"
    assert get_resp_header(conn, "content-range") == ["bytes 2-5/10"]
  end

  test "serves an open-ended byte range" do
    %{conn: conn, rip: rip} = completed_rip_fixture("0123456789")

    conn = Plug.Conn.put_req_header(conn, "range", "bytes=7-") |> get(~p"/rips/#{rip.id}/video")

    assert response(conn, 206) == "789"
    assert get_resp_header(conn, "content-range") == ["bytes 7-9/10"]
  end

  test "serves a suffix byte range" do
    %{conn: conn, rip: rip} = completed_rip_fixture("0123456789")

    conn = Plug.Conn.put_req_header(conn, "range", "bytes=-4") |> get(~p"/rips/#{rip.id}/video")

    assert response(conn, 206) == "6789"
    assert get_resp_header(conn, "content-range") == ["bytes 6-9/10"]
  end

  test "clamps an end byte beyond the file size" do
    %{conn: conn, rip: rip} = completed_rip_fixture("0123456789")

    conn =
      Plug.Conn.put_req_header(conn, "range", "bytes=5-999") |> get(~p"/rips/#{rip.id}/video")

    assert response(conn, 206) == "56789"
    assert get_resp_header(conn, "content-range") == ["bytes 5-9/10"]
  end

  test "rejects an unsatisfiable byte range" do
    %{conn: conn, rip: rip} = completed_rip_fixture("0123456789")

    conn = Plug.Conn.put_req_header(conn, "range", "bytes=10-") |> get(~p"/rips/#{rip.id}/video")

    assert response(conn, 416)
    assert get_resp_header(conn, "content-range") == ["bytes */10"]
  end

  test "serves video with a valid signed token without a session" do
    %{rip: rip} = completed_rip_fixture("0123456789")

    conn = get(build_conn(), ~p"/rips/#{rip.id}/video?token=#{JackWeb.RipStream.sign(rip.id)}")

    assert response(conn, 200) == "0123456789"
  end

  test "serves a completed Rip to an authenticated non-creator" do
    %{rip: rip} = completed_rip_fixture("0123456789")
    other_user = user_fixture()

    conn =
      build_conn()
      |> log_in_user(other_user)
      |> get(~p"/rips/#{rip.id}/video")

    assert response(conn, 200) == "0123456789"
  end

  test "serves a byte range with a valid signed token" do
    %{rip: rip} = completed_rip_fixture("0123456789")

    conn =
      build_conn()
      |> Plug.Conn.put_req_header("range", "bytes=0-3")
      |> get(~p"/rips/#{rip.id}/video?token=#{JackWeb.RipStream.sign(rip.id)}")

    assert response(conn, 206) == "0123"
  end

  test "rejects an invalid token without a session" do
    %{rip: rip} = completed_rip_fixture("0123456789")

    conn = get(build_conn(), ~p"/rips/#{rip.id}/video?token=garbage")

    assert redirected_to(conn) == ~p"/users/log-in"
  end

  test "rejects a token signed for a different rip" do
    %{rip: rip} = completed_rip_fixture("0123456789")

    conn = get(build_conn(), ~p"/rips/#{rip.id}/video?token=#{JackWeb.RipStream.sign(999_999)}")

    assert redirected_to(conn) == ~p"/users/log-in"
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

  defp completed_rip_fixture(content) do
    user = user_fixture()
    scope = Scope.for_user(user)
    root = Path.join(System.tmp_dir!(), "rip_video_#{System.unique_integer([:positive])}")
    File.mkdir_p!(root)
    ApplicationEnv.put(:jack, :rip, staging_root: root)
    ExUnit.Callbacks.on_exit(fn -> File.rm_rf(root) end)

    rip = rip_fixture(scope, %{status: :completed})
    assert {:ok, output_dir} = Staging.prepare_attempt(rip.id, 1)
    file_path = Path.join(output_dir, "movie.mkv")
    File.write!(file_path, content)

    {:ok, rip} = Jack.Repo.update(Rip.lifecycle_changeset(rip, %{file_path: file_path}))
    %{conn: log_in_user(build_conn(), user), rip: rip}
  end
end
