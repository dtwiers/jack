defmodule JackWeb.RouterAuthTest do
  use JackWeb.ConnCase, async: true

  @protected_rip_paths ["/", "/ripper", "/ripper/0", "/rips", "/rips/123"]

  test "unauthenticated requests to key rip routes redirect to login" do
    for path <- @protected_rip_paths do
      conn = build_conn() |> get(path)
      assert redirected_to(conn) == ~p"/users/log-in"
    end
  end

  test "authenticated users reach the rip list" do
    conn =
      build_conn()
      |> log_in_user(Jack.AccountsFixtures.user_fixture())
      |> get(~p"/rips")

    assert html_response(conn, 200)
  end
end
