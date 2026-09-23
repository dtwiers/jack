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

  test "queues one Rip and one Oban job from the title selection screen", %{
    conn: conn,
    scope: scope
  } do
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

    for {code, value} <- [
          {2, "Main Feature"},
          {9, "00:00:01"},
          {11, "1"},
          {16, "00000.m2ts"},
          {26, "00000.m2ts"}
        ] do
      MasterStatus.ripper_log_message(
        %TitleInformation{title: 0, id: code, code: 0, value: value},
        operation: :info,
        operation_id: operation_id,
        drive_index: 0
      )
    end

    MasterStatus.get_state()
    {:ok, view, _html} = live(conn, ~p"/ripper/0")

    assert has_element?(view, "#rip-title-0")

    view
    |> element("#rip-title-0")
    |> render_click()

    assert [%{id: rip_id, skip_disc_validation: true, active_job_id: job_id}] =
             Media.list_rips(scope)

    assert %{args: %{"rip_id" => ^rip_id}} = Repo.get!(Oban.Job, job_id)
    assert_redirect(view, ~p"/ripper/identify?type=new_rip&id=#{rip_id}")
  end

  defp isolate_master_status(_context) do
    MasterStatusSupport.setup_isolated_master_status()
  end
end
