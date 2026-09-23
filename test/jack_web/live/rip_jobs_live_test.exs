defmodule JackWeb.RipJobsLiveTest do
  use JackWeb.ConnCase, async: false

  import Jack.MediaFixtures
  import Phoenix.LiveViewTest

  alias Jack.Media
  alias Jack.Media.Rip
  alias Jack.Media.Ripping
  alias Jack.Repo

  setup :register_and_log_in_user

  test "streams every durable status and omits delete for active rips", %{
    conn: conn,
    scope: scope
  } do
    rips =
      for status <- [
            :pending,
            :validating_disc,
            :waiting_for_disc,
            :ripping,
            :retrying,
            :cancelling,
            :completed,
            :failed,
            :cancelled
          ] do
        rip_fixture(scope, %{disc_name: "#{status} disc", status: status})
      end

    active_rip = Enum.find(rips, &(&1.status == :ripping))

    Repo.update!(
      Rip.lifecycle_changeset(active_rip, %{
        current_attempt: 2,
        current_progress_percent: 42,
        current_task: "Reading title"
      })
    )

    {:ok, view, _html} = live(conn, ~p"/rips")

    assert has_element?(view, "#rip-jobs-cards[phx-update='stream']")

    for rip <- rips do
      assert has_element?(view, "#rip-job-card-#{rip.id}")
    end

    assert has_element?(view, "#rip-job-progress-#{active_rip.id}")
    assert has_element?(view, "#rip-job-cancel-#{active_rip.id}")
    refute has_element?(view, "#rip-job-delete-#{active_rip.id}")
  end

  test "refreshes from global rip events and handles basic lifecycle actions", %{
    conn: conn,
    scope: scope
  } do
    {:ok, view, _html} = live(conn, ~p"/rips")

    pending = rip_fixture(scope, %{disc_name: "Pending Action", status: :pending})

    assert has_element?(view, "#rip-job-card-#{pending.id}")

    view
    |> element("#rip-job-cancel-#{pending.id}")
    |> render_click()

    assert Media.get_rip!(scope, pending.id).status == :cancelled

    failed = rip_fixture(scope, %{disc_name: "Failed Action", status: :failed})

    assert has_element?(view, "#rip-job-retry-#{failed.id}")

    view
    |> element("#rip-job-retry-#{failed.id}")
    |> render_click()

    assert Media.get_rip!(scope, failed.id).status == :pending
  end

  test "checks a waiting rip again", %{conn: conn, scope: scope} do
    completed = rip_fixture(scope, %{status: :completed})
    assert {:ok, waiting} = Media.rerip(scope, completed)
    assert {:ok, _rip} = Ripping.claim(waiting.id, waiting.active_job_id)
    assert {:ok, waiting} = Ripping.begin_waiting_for_disc(waiting.id)

    {:ok, view, _html} = live(conn, ~p"/rips")

    assert has_element?(view, "#rip-job-check-again-#{waiting.id}")

    view
    |> element("#rip-job-check-again-#{waiting.id}")
    |> render_click()

    assert Media.get_rip!(scope, waiting.id).status == :pending
  end

  test "a second authenticated user sees and retries a shared Rip", %{scope: scope} do
    failed = rip_fixture(scope, %{disc_name: "Shared Failed", status: :failed})

    other_conn = build_conn() |> log_in_user(Jack.AccountsFixtures.user_fixture())
    {:ok, view, _html} = live(other_conn, ~p"/rips")

    assert has_element?(view, "#rip-job-card-#{failed.id}")
    assert has_element?(view, "#rip-job-retry-#{failed.id}")

    view
    |> element("#rip-job-retry-#{failed.id}")
    |> render_click()

    retried = Media.get_rip!(scope, failed.id)
    assert retried.status == :pending
    assert retried.created_by_user_id == scope.user.id

    refute has_element?(view, "#rip-job-retry-#{failed.id}")
    assert has_element?(view, "#rip-job-start-#{failed.id}")
  end
end
