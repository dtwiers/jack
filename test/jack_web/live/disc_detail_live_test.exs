defmodule JackWeb.DiscDetailLiveTest do
  use JackWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias Jack.MasterStatus
  alias Jack.Media
  alias Jack.Repo
  alias Jack.Ripper.Operation
  alias Jack.Ripper.Parser.Messages.DriveScanMessage
  alias Jack.Ripper.Parser.Messages.TitleInformation
  alias Jack.TestSupport.MasterStatus, as: MasterStatusSupport

  setup :register_and_log_in_user
  setup :isolate_master_status

  test "disables title scanning while the drive has an active info operation", %{conn: conn} do
    MasterStatus.ripper_log_message(%DriveScanMessage{
      index: 0,
      status: :open,
      flags: 12,
      disc_type: :blu_ray,
      device_name: "/dev/sr0",
      drive_name: "Example Drive",
      disc_name: "Example Disc"
    })

    MasterStatus.register_ripper_operation(%Operation{
      id: make_ref(),
      kind: :info,
      drive_index: 0,
      owner_pid: self()
    })

    assert %MasterStatus{} = MasterStatus.get_state()

    {:ok, view, _html} = live(conn, ~p"/ripper/0")

    assert has_element?(view, "#scan-for-titles[disabled]")
    assert has_element?(view, "#scan-for-titles.btn-disabled")
  end

  test "selects multiple scanned titles and queues them in raw index order", %{
    conn: conn,
    scope: scope
  } do
    scan_disc([{0, 10}, {2, 20}])
    {:ok, view, _html} = live(conn, ~p"/ripper/0")

    assert has_element?(view, "#rip-title-selection")
    assert has_element?(view, "#rip-selected[disabled]")
    assert has_element?(view, "#rip-title-card-0 ~ #rip-title-card-2")

    view |> element("#select-all-titles") |> render_click()
    assert has_element?(view, "#rip-title-checkbox-0[checked]")
    assert has_element?(view, "#rip-title-checkbox-2[checked]")
    assert has_element?(view, "#rip-selected-count", "2 selected")
    assert has_element?(view, "#rip-selected-size", "30 B")
    refute has_element?(view, "#rip-selected[disabled]")

    render_change(
      element(view, "#rip-title-selection"),
      %{"selection" => %{"title_indexes" => %{"0" => "true", "2" => "false"}}}
    )

    assert has_element?(view, "#rip-selected-count", "1 selected")
    assert has_element?(view, "#rip-selected-size", "10 B")

    view |> element("#clear-title-selection") |> render_click()
    assert has_element?(view, "#rip-selected-count", "0 selected")
    assert has_element?(view, "#rip-selected-size", "0 B")
    assert has_element?(view, "#rip-selected[disabled]")

    view |> element("#select-all-titles") |> render_click()

    render_submit(
      element(view, "#rip-title-selection"),
      %{"selection" => %{"title_indexes" => %{"0" => "true", "2" => "true"}}}
    )

    rips = Media.list_rips(scope) |> Enum.sort_by(& &1.title_index)

    assert [
             %{id: first_id, title_index: 0, active_job_id: first_job_id} = first,
             %{id: second_id, title_index: 2, active_job_id: second_job_id} = second
           ] = rips

    assert first.submission_id == second.submission_id
    assert {:ok, _uuid} = Ecto.UUID.cast(first.submission_id)
    assert %{args: %{"rip_id" => ^first_id}} = Repo.get!(Oban.Job, first_job_id)
    assert %{args: %{"rip_id" => ^second_id}} = Repo.get!(Oban.Job, second_job_id)
    assert_redirect(view, ~p"/ripper/identify?type=new_rip&id=#{first_id}")
  end

  test "updates title selection when LiveView sends unused checkbox markers", %{conn: conn} do
    scan_disc([{0, 10}, {2, 20}])
    {:ok, view, _html} = live(conn, ~p"/ripper/0")

    render_change(
      element(view, "#rip-title-selection"),
      %{
        "selection" => %{
          "title_indexes" => %{"0" => "true", "2" => "false", "_unused_2" => ""}
        }
      }
    )

    assert has_element?(view, "#rip-selected-count", "1 selected")
    assert has_element?(view, "#rip-selected-size", "10 B")
  end

  test "rejects malformed and forged selection indexes atomically", %{conn: conn, scope: scope} do
    scan_disc([{0, 10}, {2, 20}])
    {:ok, view, _html} = live(conn, ~p"/ripper/0")

    for indexes <- [%{"0" => "true", "99" => "true"}, %{"0suffix" => "true"}] do
      render_submit(
        element(view, "#rip-title-selection"),
        %{"selection" => %{"title_indexes" => indexes}}
      )

      assert Media.list_rips(scope) == []
      refute Enum.any?(Repo.all(Oban.Job), &(&1.queue == "rip"))
    end
  end

  test "clears a selection when the current scan fingerprint changes", %{
    conn: conn,
    scope: scope
  } do
    scan_disc([{0, 10}, {2, 20}])
    {:ok, view, _html} = live(conn, ~p"/ripper/0")

    MasterStatus.ripper_log_message(
      %TitleInformation{title: 0, id: 16, code: 0, value: "changed.m2ts"},
      operation: :info,
      drive_index: 0
    )

    MasterStatus.get_state()

    render_submit(
      element(view, "#rip-title-selection"),
      %{"selection" => %{"title_indexes" => %{"0" => "true"}}}
    )

    assert Media.list_rips(scope) == []
  end

  test "shows existing matching Rips instead of eligible checkboxes", %{conn: conn, scope: scope} do
    scan_disc([{0, 10}, {2, 20}])

    disc =
      MasterStatus.get_state().ripper_state.system.drives
      |> Enum.find(&(&1.index == 0))
      |> Map.fetch!(:disc)

    assert {:ok, [%{title_index: 0}]} = Media.create_rip_submission(scope, disc, 0, [0])

    {:ok, view, _html} = live(conn, ~p"/ripper/0")

    assert has_element?(view, "#rip-title-existing-0")
    refute has_element?(view, "#rip-title-checkbox-0")
    view |> element("#select-all-titles") |> render_click()
    assert has_element?(view, "#rip-selected-count", "1 selected")
    assert has_element?(view, "#rip-title-checkbox-2[checked]")
  end

  test "shows Unknown if any selected title lacks a scanned size", %{conn: conn} do
    scan_disc([{0, 10}, {2, nil}])
    {:ok, view, _html} = live(conn, ~p"/ripper/0")

    view |> element("#select-all-titles") |> render_click()

    assert has_element?(view, "#rip-selected-size", "Unknown")
  end

  defp scan_disc(titles) do
    MasterStatus.ripper_log_message(%DriveScanMessage{
      index: 0,
      status: :closed,
      flags: 12,
      disc_type: :blu_ray,
      device_name: "/dev/sr0",
      drive_name: "Example Drive",
      disc_name: "Example Disc"
    })

    operation_id = make_ref()

    MasterStatus.register_ripper_operation(%Operation{
      id: operation_id,
      kind: :info,
      drive_index: 0,
      owner_pid: self()
    })

    Enum.each(titles, fn {index, size_bytes} ->
      fields = [
        {2, "Title #{index}"},
        {9, "00:00:01"},
        {16, "0000#{index}.m2ts"},
        {26, "0000#{index}.m2ts"}
      ]

      fields = if is_integer(size_bytes), do: [{11, to_string(size_bytes)} | fields], else: fields

      for {code, value} <- fields do
        MasterStatus.ripper_log_message(
          %TitleInformation{title: index, id: code, code: 0, value: value},
          operation: :info,
          operation_id: operation_id,
          drive_index: 0
        )
      end
    end)

    MasterStatus.get_state()
  end

  defp isolate_master_status(_context) do
    MasterStatusSupport.setup_isolated_master_status()
  end
end
