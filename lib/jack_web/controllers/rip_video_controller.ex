defmodule JackWeb.RipVideoController do
  use JackWeb, :controller

  alias Jack.Accounts.User
  alias Jack.Media
  alias JackWeb.RipStream

  def show(conn, %{"id" => id} = params) do
    rip = Media.get_rip_by_id(id)
    fallback_path = if rip, do: ~p"/rips/#{rip.id}", else: ~p"/rips"

    cond do
      is_nil(rip) ->
        not_available(conn, fallback_path)

      authorize(conn, rip.id, params["token"]) == :ok ->
        case Media.playable_file_path(rip) do
          {:ok, file_path} -> stream_video(conn, file_path)
          {:error, _reason} -> not_available(conn, fallback_path)
        end

      true ->
        conn
        |> put_flash(:error, "You must log in to access this page.")
        |> redirect(to: ~p"/users/log-in")
    end
  end

  defp not_available(conn, fallback_path) do
    conn
    |> put_flash(:error, "Rip file is not available")
    |> redirect(to: fallback_path)
  end

  # Range support lets mpv/VLC stream and seek over HTTP instead of
  # downloading the whole file first. Only single byte ranges are served;
  # anything else falls back to a full response.
  defp stream_video(conn, file_path) do
    file_size = File.stat!(file_path).size

    conn
    |> put_resp_content_type("video/x-matroska")
    |> put_resp_header("accept-ranges", "bytes")
    |> respond_with_range(file_path, file_size)
  end

  defp respond_with_range(conn, file_path, file_size) do
    case parse_range(get_req_header(conn, "range"), file_size) do
      {start_offset, length} ->
        conn
        |> put_resp_header(
          "content-range",
          "bytes #{start_offset}-#{start_offset + length - 1}/#{file_size}"
        )
        |> send_file(206, file_path, start_offset, length)

      :full ->
        send_file(conn, 200, file_path)

      :unsatisfiable ->
        conn
        |> put_resp_header("content-range", "bytes */#{file_size}")
        |> send_resp(416, "")
    end
  end

  defp parse_range(["bytes=" <> range], file_size) do
    case String.split(range, "-", parts: 2) do
      [start, ""] ->
        with {start_offset, ""} <- Integer.parse(start),
             true <- start_offset < file_size do
          {start_offset, file_size - start_offset}
        else
          _ -> :unsatisfiable
        end

      ["", suffix] ->
        with {suffix_length, ""} <- Integer.parse(suffix),
             true <- suffix_length > 0 do
          length = min(suffix_length, file_size)
          {file_size - length, length}
        else
          _ -> :unsatisfiable
        end

      [start, end_byte] ->
        with {start_offset, ""} <- Integer.parse(start),
             {end_offset, ""} <- Integer.parse(end_byte),
             true <- start_offset <= end_offset and start_offset < file_size do
          last = min(end_offset, file_size - 1)
          {start_offset, last - start_offset + 1}
        else
          _ -> :unsatisfiable
        end

      _ ->
        :full
    end
  end

  defp parse_range(_range_header, _file_size), do: :full

  defp authorize(conn, rip_id, token) when is_binary(token) do
    case RipStream.verify(rip_id, token) do
      :ok -> :ok
      {:error, _reason} -> session_authorized?(conn)
    end
  end

  defp authorize(conn, _rip_id, _token), do: session_authorized?(conn)

  defp session_authorized?(conn) do
    case conn.assigns[:current_scope] && conn.assigns.current_scope.user do
      %User{} -> :ok
      _ -> {:error, :unauthorized}
    end
  end
end
