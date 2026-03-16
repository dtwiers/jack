defmodule JackWeb.PageControllerTest do
  use JackWeb.ConnCase

  test "GET /", %{conn: conn} do
    conn = get(conn, ~p"/")
    assert html_response(conn, 200) =~ "jack"
  end
end
