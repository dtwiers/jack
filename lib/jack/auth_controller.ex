defmodule Jack.AuthController do
  use JackWeb, :controller

  alias Jack.Accounts
  alias Jack.Accounts.User
  alias JackWeb.UserAuth

  @client_id Application.compile_env(:jack, [Jack.AuthController, :client_id], nil)
  @client_secret Application.compile_env(:jack, [Jack.AuthController, :client_secret], nil)

  plug Oidcc.Plug.Authorize,
       [
         provider: Jack.OpenIDProvider,
         client_id: @client_id,
         client_secret: @client_secret,
         redirect_uri: &__MODULE__.callback_uri/0,
         scopes: ["openid", "profile", "email"]
       ]
       when action in [:authorize]

  plug Oidcc.Plug.AuthorizationCallback,
       [
         provider: Jack.OpenIDProvider,
         client_id: @client_id,
         client_secret: @client_secret,
         redirect_uri: &__MODULE__.callback_uri/0
       ]
       when action in [:callback]

  @doc false
  def callback_uri, do: url(~p"/auth/callback")

  @doc """
  Redirects to the OIDC provider for authentication.
  The Oidcc.Plug.Authorize plug handles the redirect.
  """
  def authorize(conn, _params), do: conn

  @doc """
  Handles the OIDC callback after authentication.
  """
  def callback(
        %Plug.Conn{private: %{Oidcc.Plug.AuthorizationCallback => {:ok, {_token, userinfo}}}} =
          conn,
        _params
      ) do
    user = find_or_create_user(userinfo)
    conn = UserAuth.log_in_user(conn, user)
    redirect(conn, to: UserAuth.signed_in_path(conn))
  end

  def callback(
        %Plug.Conn{private: %{Oidcc.Plug.AuthorizationCallback => {:error, reason}}} = conn,
        _params
      ) do
    conn
    |> put_flash(:error, "Authentication failed: #{inspect(reason)}")
    |> redirect(to: ~p"/users/log-in")
  end

  @doc """
  Finds or creates a user from OIDC userinfo.
  Public for testing purposes.
  """
  def find_or_create_user(%{"email" => email}) do
    email = String.downcase(email)

    case Accounts.get_user_by_email(email) do
      nil ->
        {:ok, user} = Accounts.register_user(%{email: email})
        {:ok, user} = Jack.Repo.update(User.confirm_changeset(user))
        user

      user ->
        user
    end
  end

  def find_or_create_user(userinfo) do
    raise "OIDC user info missing email: #{inspect(userinfo)}"
  end
end
