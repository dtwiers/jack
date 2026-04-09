defmodule JackWeb.DevToolsController do
  use JackWeb, :controller

  def show(conn, _) do
    result = %{
      workspace: %{
        root: __DIR__ |> Path.dirname() |> Path.dirname() |> Path.dirname(),
        uuid: "136298cf-8acd-4903-9e45-e7373e2290f3"
      }
    }

    json(conn, result)
  end
end
