defmodule JackWeb.RipJobsLiveTest do
  use JackWeb.ConnCase, async: false

  import Jack.MediaFixtures
  import Phoenix.LiveViewTest

  alias Jack.Media
  alias Jack.Media.Rip
  alias Jack.Media.Ripping
  alias Jack.Repo
  alias Jack.Ripper.RipWorker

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

  test "renders Oban queue position and zero-based title indexes", %{conn: conn, scope: scope} do
    rip = rip_fixture(scope, %{title_index: 0, title_name: "Main Feature"})
    {:ok, job} = Oban.insert(RipWorker.new(%{rip_id: rip.id}))
    Repo.update!(Rip.lifecycle_changeset(rip, %{active_job_id: job.id}))

    {:ok, view, _html} = live(conn, ~p"/rips")

    assert has_element?(view, "#rip-job-queue-position-#{job.id}", "Next")
    assert has_element?(view, "#rip-job-title-#{rip.id}", "Main Feature • Title 0 • Drive 42")
  end

  test "previews and cancels only queued members of one submission", %{conn: conn, scope: scope} do
    disc = submission_disc(Enum.to_list(0..5))

    assert {:ok, rips} = Media.create_rip_submission(scope, disc, 4, Enum.to_list(0..5))

    [pending, waiting, retrying, validating, ripping, cancelling] =
      Enum.zip(rips, [
        :pending,
        :waiting_for_disc,
        :retrying,
        :validating_disc,
        :ripping,
        :cancelling
      ])
      |> Enum.map(fn {rip, status} ->
        Repo.update!(Rip.lifecycle_changeset(rip, %{status: status}))
      end)

    {:ok, view, _html} = live(conn, ~p"/rips")

    view
    |> element("#rip-job-cancel-remaining-#{pending.id}")
    |> render_click()

    assert has_element?(view, "#cancel-remaining-modal")
    assert has_element?(view, "#cancel-remaining-cancel-list", "Will cancel (3)")
    assert has_element?(view, "#cancel-remaining-title-indexes", "Title 0")
    assert has_element?(view, "#cancel-remaining-title-indexes", "Title 2")
    assert has_element?(view, "#cancel-remaining-active-list", "Title 3")
    assert has_element?(view, "#cancel-remaining-active-list", "Title 5")

    view |> element("#confirm-cancel-remaining") |> render_click()

    for rip <- [pending, waiting, retrying] do
      assert Media.get_rip!(scope, rip.id).status == :cancelled
      assert Repo.get!(Oban.Job, rip.active_job_id).state == "cancelled"
    end

    assert Media.get_rip!(scope, validating.id).status == :validating_disc
    assert Media.get_rip!(scope, ripping.id).status == :ripping
    assert Media.get_rip!(scope, cancelling.id).status == :cancelling
    refute has_element?(view, "#rip-job-cancel-remaining-#{pending.id}")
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

  defp submission_disc(indexes) do
    titles =
      Map.new(indexes, fn index ->
        source_file = "title-#{index}.m2ts"

        {index,
         %Jack.Ripper.State.Title{
           index: index,
           name: "Title #{index}",
           duration: "00:10:00",
           size_bytes: 10,
           source_file: source_file,
           segment_map: source_file
         }}
      end)

    %Jack.Ripper.State.Disc{
      disc_type: :blu_ray,
      name: "Cancellation Disc",
      volume_name: "CANCEL",
      titles: titles
    }
  end
end
