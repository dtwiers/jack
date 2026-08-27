defmodule JackWeb.RipStreamTest do
  use ExUnit.Case, async: true

  alias JackWeb.RipStream

  test "signs and verifies a rip-bound stream token" do
    token = RipStream.sign(7)

    assert :ok = RipStream.verify(7, token)
    assert {:error, :rip_mismatch} = RipStream.verify(8, token)
  end

  test "rejects invalid tokens" do
    assert {:error, :invalid_token} = RipStream.verify(7, "not-a-token")
  end

  test "builds an absolute stream url containing the signed token" do
    uri = RipStream.url(7) |> URI.parse()

    assert uri.scheme == "http"
    assert uri.host == "localhost"
    assert uri.path == "/rips/7/video"
    assert %{"token" => token} = URI.decode_query(uri.query)
    assert :ok = RipStream.verify(7, token)
  end
end
