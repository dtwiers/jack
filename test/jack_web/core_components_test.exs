defmodule JackWeb.CoreComponentsTest do
  use JackWeb.ConnCase, async: true

  import Phoenix.Component
  import Phoenix.LiveViewTest

  alias JackWeb.CoreComponents

  describe "badge/1" do
    test "renders semantic badge variants and inverse styling", %{conn: conn} do
      assigns = %{}

      html =
        rendered_to_string(~H"""
        <div>
          <CoreComponents.badge variant={:success}>Completed</CoreComponents.badge>
          <CoreComponents.badge variant={:primary} inverse size={:md} icon="hero-sparkles">
            HDR
          </CoreComponents.badge>
        </div>
        """)

      assert html =~ "Completed"
      assert html =~ "HDR"
      assert html =~ "rounded-md"
      assert html =~ "bg-success/10"
      assert html =~ "bg-primary"
      assert html =~ "hero-sparkles"
      refute html =~ "rounded-full"
      assert conn
    end
  end
end
