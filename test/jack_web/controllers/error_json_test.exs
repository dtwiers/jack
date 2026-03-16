defmodule JackWeb.ErrorJSONTest do
  use JackWeb.ConnCase, async: true

  test "renders 404 JSON" do
    assert JackWeb.ErrorJSON.render("404.json", []) == %{errors: %{detail: "Not Found"}}
  end

  test "renders 500 JSON" do
    assert JackWeb.ErrorJSON.render("500.json", []) == %{
             errors: %{detail: "Internal Server Error"}
           }
  end
end
