defmodule JackWeb.PageController do
  use JackWeb, :controller

  def home(conn, _params) do
    render(conn, :home)
  end
end
