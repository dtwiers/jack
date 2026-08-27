defmodule JackWeb.Router do
  use JackWeb, :router

  import JackWeb.UserAuth

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {JackWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :fetch_current_scope_for_user
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/auth" do
    pipe_through [:browser]

    get "/authorize", Jack.AuthController, :authorize
    get "/callback", Jack.AuthController, :callback
    post "/callback", Jack.AuthController, :callback
  end

  # Other scopes may use custom stacks.
  # scope "/api", JackWeb do
  #   pipe_through :api
  # end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:jack, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: JackWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview

      live_session :dev_routes,
        on_mount: [{JackWeb.UserAuth, :mount_current_scope}] do
        live "/show-and-tell", JackWeb.ShowAndTellLive, :index
      end
    end

    scope "/.well-known" do
      pipe_through :browser

      get "/appspecific/com.chrome.devtools.json", JackWeb.DevToolsController, :show
    end
  end

  ## Authentication routes

  scope "/", JackWeb do
    pipe_through [:browser, :require_authenticated_user]

    live_session :require_authenticated_user,
      on_mount: [{JackWeb.UserAuth, :require_authenticated}] do
      live "/", HomeLive, :index
      live "/users/settings", UserLive.Settings, :edit
      live "/users/settings/confirm-email/:token", UserLive.Settings, :confirm_email
      live "/ripper", RipperLive, :index
      live "/ripper/identify", IdentityLive, :ripper_identify
      live "/rips", RipJobsLive, :index
      live "/rips/:id", RipDetailLive, :show
      live "/ripper/:drive_index", DiscDetailLive, :show
    end

    post "/users/update-password", UserSessionController, :update_password
  end

  # Rip video streaming accepts a browser session or a signed token so
  # external players (mpv, VLC) can stream without a browser login.
  scope "/", JackWeb do
    pipe_through [:browser]

    get "/rips/:id/video", RipVideoController, :show
  end

  scope "/", JackWeb do
    pipe_through [:browser]

    live_session :current_user,
      on_mount: [{JackWeb.UserAuth, :mount_current_scope}] do
      live "/users/register", UserLive.Registration, :new
      live "/users/log-in", UserLive.Login, :new
      live "/users/log-in/:token", UserLive.Confirmation, :new
    end

    post "/users/log-in", UserSessionController, :create
    delete "/users/log-out", UserSessionController, :delete
  end
end
