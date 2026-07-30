defmodule JackWeb.AuthControllerConfigTest do
  use JackWeb.ConnCase

  alias Jack.{AuthController, OpenIDProvider}
  alias Jack.TestSupport.ApplicationEnv

  test "returns error when OIDC provider is not configured", %{conn: conn} do
    ApplicationEnv.delete(:jack, OpenIDProvider)
    ApplicationEnv.delete(:jack, AuthController)

    assert_raise Oidcc.Plug.Authorize.Error, fn ->
      get(conn, ~p"/auth/authorize")
    end
  end
end
