defmodule JackWeb.RipVideoController do
  use JackWeb, :controller

  alias Jack.Media

  def show(conn, %{"id" => id}) do
    rip = Media.get_rip!(conn.assigns.current_scope, id)

    case Media.playable_file_path(rip) do
      {:ok, file_path} ->
        conn
        |> put_resp_content_type("video/x-matroska")
        |> send_file(200, file_path)

      {:error, :file_not_found} ->
        conn
        |> put_flash(:error, "Rip file is not available")
        |> redirect(to: ~p"/rips/#{rip.id}")
    end
  end
end
