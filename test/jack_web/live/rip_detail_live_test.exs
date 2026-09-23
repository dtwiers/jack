defmodule JackWeb.RipDetailLiveTest do
  use JackWeb.ConnCase, async: false

  import Jack.MediaFixtures
  import Phoenix.LiveViewTest

  alias Jack.Media
  alias Jack.Media.Rip
  alias Jack.Media.Ripping
  alias Jack.Ripper.Staging
  alias Jack.TestSupport.ApplicationEnv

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

  test "offers a manual start action for pending Rips", %{conn: conn, scope: scope} do
    rip = rip_fixture(scope)
    {:ok, view, _html} = live(conn, ~p"/rips/#{rip.id}")

    assert has_element?(view, "#rip-detail-start")

    view
    |> element("#rip-detail-start")
    |> render_click()

    started = Media.get_rip!(scope, rip.id)
    assert started.status == :pending
    assert is_integer(started.active_job_id)
  end

  test "offers a copyable external stream link for playable rips", %{conn: conn, scope: scope} do
    root = Path.join(System.tmp_dir!(), "rip_detail_stream_#{System.unique_integer([:positive])}")
    File.mkdir_p!(root)
    ApplicationEnv.put(:jack, :rip, staging_root: root)
    ExUnit.Callbacks.on_exit(fn -> File.rm_rf(root) end)

    rip = rip_fixture(scope, %{status: :completed})
    assert {:ok, output_dir} = Staging.prepare_attempt(rip.id, 1)
    file_path = Path.join(output_dir, "movie.mkv")
    File.write!(file_path, "output")

    {:ok, _rip} =
      Jack.Repo.update(
        Rip.lifecycle_changeset(rip, %{file_path: file_path, output_path: output_dir})
      )

    {:ok, view, _html} = live(conn, ~p"/rips/#{rip.id}")

    assert has_element?(view, "#copy-stream-link")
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

  test "a second authenticated user sees and operates a shared Rip", %{scope: scope} do
    rip = rip_fixture(scope)
    assert {:ok, attempt} = Ripping.begin_attempt(rip.id, "/tmp/rip-#{rip.id}/attempt-1")

    assert {:ok, _attempt} =
             Ripping.finish_attempt(rip.id, attempt.id, :failed, "MakeMKV exited with status 1")

    assert {:ok, failed} = Ripping.fail(rip.id, "MakeMKV exited with status 1")

    other_conn = build_conn() |> log_in_user(Jack.AccountsFixtures.user_fixture())
    {:ok, view, _html} = live(other_conn, ~p"/rips/#{failed.id}")

    assert has_element?(view, "#rip-detail-progress")
    assert has_element?(view, "#rip-attempt-1")
    assert has_element?(view, "#rip-detail-retry")

    view
    |> element("#rip-detail-retry")
    |> render_click()

    retried = Media.get_rip!(scope, failed.id)
    assert retried.status == :pending
    assert retried.created_by_user_id == scope.user.id
    assert has_element?(view, "#rip-detail-start")
  end
end
