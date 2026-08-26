defmodule JackWeb.RipDetailLiveTest do
  use JackWeb.ConnCase, async: false

  import Jack.MediaFixtures
  import Phoenix.LiveViewTest

  alias Jack.Media
  alias Jack.Media.Ripping

  setup :register_and_log_in_user

  test "redirects a missing rip to the rip list", %{conn: conn} do
    missing_id = 9_999_999

    assert {:error, {_redirect, %{to: "/rips"}}} = live(conn, ~p"/rips/#{missing_id}")
  end

  test "shows durable progress, the current attempt, and attempt history", %{
    conn: conn,
    scope: scope
  } do
    rip = rip_fixture(scope)
    assert {:ok, attempt} = Ripping.begin_attempt(rip.id, "/tmp/rip-#{rip.id}/attempt-1")

    assert {:ok, _rip} =
             Ripping.record_progress(rip.id, %{
               current_progress_percent: 38,
               overall_progress_percent: 24,
               current_task: "Reading title"
             })

    {:ok, view, _html} = live(conn, ~p"/rips/#{rip.id}")

    assert has_element?(view, "#rip-detail-progress")
    assert has_element?(view, "#rip-attempts")
    assert has_element?(view, "#rip-attempt-#{attempt.attempt_number}")
    assert has_element?(view, "#rip-detail-identify")
    assert has_element?(view, "#rip-detail-cancel")
    refute has_element?(view, "#rip-detail-delete")
  end

  test "retries terminal failures", %{conn: conn, scope: scope} do
    rip = rip_fixture(scope, %{status: :failed})
    {:ok, view, _html} = live(conn, ~p"/rips/#{rip.id}")

    assert has_element?(view, "#rip-detail-retry")

    view
    |> element("#rip-detail-retry")
    |> render_click()

    assert Media.get_rip!(scope, rip.id).status == :pending
  end

  test "requires confirmation before creating a rerip", %{conn: conn, scope: scope} do
    rip = rip_fixture(scope, %{status: :completed})
    {:ok, view, _html} = live(conn, ~p"/rips/#{rip.id}")

    assert has_element?(view, "#rip-detail-rerip")
    assert has_element?(view, "#rip-detail-delete")

    view
    |> element("#rip-detail-rerip")
    |> render_click()

    assert has_element?(view, "#rerip-modal")

    view
    |> element("#confirm-rerip")
    |> render_click()

    rerip = Media.list_rips(scope) |> Enum.find(&(&1.id != rip.id))
    assert_redirect(view, ~p"/rips/#{rerip.id}")
  end
end
