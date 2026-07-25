defmodule JackWeb.RipperLive do
  use JackWeb, :live_view

  alias Jack.MasterStatus
  alias Jack.Ripper.Coordinator
  alias Phoenix.PubSub
  use JackWeb.CoreComponents

  import JackWeb.Components.DriveCard

  @impl true
  def render(assigns) do
    drives = assigns.state.ripper_state.system.drives || []
    active_drives = Enum.reject(drives, fn drive -> drive.status == :not_attached end)

    scan_status =
      assigns.state.ripper_state.system.status || :not_started

    assigns =
      assigns
      |> assign(:drives, drives)
      |> assign(:active_drives, active_drives)
      |> assign(:scan_status, scan_status)

    ~H"""
    <Layouts.app
      flash={@flash}
      current_scope={@current_scope}
      socket={@socket}
      current_path={@current_path}
    >
      <div class="space-y-6">
        <div class="flex items-center justify-between">
          <div>
            <h1 class="text-2xl font-bold">Disc Ripper</h1>
            <p class="text-base-content/70">Scan drives and rip discs to MKV</p>
          </div>
          <.button
            phx-click="scan_drives"
            phx-disable-with="Scanning..."
            variant={:active}
            color={:neutral}
            loading?={@scan_status == :in_progress}
            icon="hero-arrow-path"
          >
            Scan Drives
          </.button>
        </div>

        <div
          :if={@scan_status == :in_progress and @active_drives == []}
          class="flex items-center gap-2 text-base-content/70"
        >
          <.icon name="hero-arrow-path" class="size-4 motion-safe:animate-spin" />
          <span>Scanning drives...</span>
        </div>

        <div
          :if={@drives == [] and @scan_status not in [:in_progress, :error]}
          class="text-center py-12 text-base-content/50"
        >
          <.icon name="hero-circle-stack" class="size-12 mx-auto mb-4 opacity-50" />
          <p>No drives detected. Click "Scan Drives" to refresh.</p>
        </div>

        <div class="drive-list flex flex-col gap-4">
          <.drive_card
            :for={drive <- @active_drives}
            name={drive.drive_name}
            device={drive.device_name}
            index={drive.index}
            status={drive.status}
            disc={drive.disc}
            loading?={@scan_status == :in_progress}
          />
        </div>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    PubSub.subscribe(Jack.PubSub, "master_state")
    state = MasterStatus.get_state()

    {:ok,
     socket
     |> assign(state: state, scanning_ref: nil)}
  end

  @impl true
  def handle_event("scan_drives", _params, socket) do
    %Task{ref: ref} = Coordinator.scan()

    {:noreply, assign(socket, scanning_ref: ref)}
  end

  @impl true
  def handle_event("select_drive", %{"index" => _index_str}, socket) do
    {:noreply, socket}
  end

  @impl true
  def handle_event("cancel_load", _params, socket) do
    {:noreply, socket}
  end

  @impl true
  def handle_event("show_cancel_modal", %{"job-id" => _job_id, "disc-name" => _disc_name}, socket) do
    {:noreply, socket}
  end

  @impl true
  def handle_info(%MasterStatus{} = state, socket) do
    {:noreply,
     socket
     |> assign(:state, state)}
  end

  @impl true
  def handle_info({:DOWN, _ref, :process, _pid, _exit_status}, socket) do
    # stray task completion messages
    {:noreply, socket}
  end

  @impl true
  def handle_info({_ref, :ok}, socket) do
    # stray task creation messages
    {:noreply, socket}
  end
end
