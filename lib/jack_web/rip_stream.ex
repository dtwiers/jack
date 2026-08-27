defmodule JackWeb.RipStream do
  @moduledoc """
  Signed, expiring stream links for Rip videos.

  External players such as mpv or VLC cannot share the browser session, so
  stream links carry a `Phoenix.Token` bound to the Rip id. Tokens are
  generated fresh on demand and expire after the configured TTL.
  """

  @salt "rip video stream"
  @default_ttl_seconds 3600

  use JackWeb, :verified_routes

  def sign(rip_id) when is_integer(rip_id) do
    Phoenix.Token.sign(JackWeb.Endpoint, @salt, rip_id)
  end

  def url(rip_id) when is_integer(rip_id) do
    path = ~p"/rips/#{rip_id}/video?token=#{sign(rip_id)}"
    URI.merge(JackWeb.Endpoint.url(), path) |> URI.to_string()
  end

  def verify(rip_id, token) when is_integer(rip_id) and is_binary(token) do
    case Phoenix.Token.verify(JackWeb.Endpoint, @salt, token, max_age: ttl_seconds()) do
      {:ok, ^rip_id} -> :ok
      {:ok, _other_rip_id} -> {:error, :rip_mismatch}
      {:error, _reason} -> {:error, :invalid_token}
    end
  end

  defp ttl_seconds do
    Application.get_env(:jack, :rip, [])
    |> Keyword.get(:stream_token_ttl_seconds, @default_ttl_seconds)
  end
end
