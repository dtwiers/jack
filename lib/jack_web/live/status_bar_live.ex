defmodule JackWeb.StatusBarLive do
  use JackWeb, :live_view

  alias Jack.MasterStatus
  alias Jack.Media
  alias JackWeb.StatusSummary
  alias Phoenix.PubSub

  @impl true
  def mount(_params, session, socket) do
    current_scope = session["current_scope"]

    if connected?(socket) do
      PubSub.subscribe(Jack.PubSub, "master_state")

      if current_scope do
        Media.subscribe_rips(current_scope)
      end
    end

    state = MasterStatus.get_state()

    {:ok,
     socket
     |> assign(:current_scope, current_scope)
     |> assign(derive_state(nil, state, list_rips(current_scope)))}
  end

  @impl true
  def handle_info(%MasterStatus{} = state, socket) do
    {:noreply, assign(socket, derive_state(socket.assigns, state, socket.assigns.rips))}
  end

  def handle_info({event, _rip}, socket) when event in [:created, :updated, :deleted] do
    {:noreply,
     assign(
       socket,
       derive_state(
         socket.assigns,
         MasterStatus.get_state(),
         list_rips(socket.assigns.current_scope)
       )
     )}
  end

  @impl true
  def handle_info(:close_panel, socket) do
    {:noreply, assign(socket, open_panel: nil)}
  end

  @impl true
  def handle_event("toggle_panel", %{"panel" => panel}, socket) do
    case panel do
      "drive" -> toggle_panel(socket, :drive)
      "rip" -> toggle_panel(socket, :rip)
      _ -> {:noreply, socket}
    end
  end

  @impl true
  def handle_event("cancel_drive", _params, socket) do
    cond do
      socket.assigns.drive_status == :scanning ->
        MasterStatus.stop_scan()

      socket.assigns.drive_status == :disc_scanning ->
        MasterStatus.stop_ripper_operation(:info)

      true ->
        :ok
    end

    {:noreply, socket}
  end

  @impl true
  def handle_event("cancel_rip", _params, socket) do
    case {socket.assigns.current_scope, socket.assigns.active_rip} do
      {nil, _} ->
        {:noreply, socket}

      {_scope, nil} ->
        {:noreply, socket}

      {scope, rip} ->
        case Media.cancel_rip(scope, rip) do
          {:ok, _updated_rip} ->
            {:noreply,
             assign(
               socket,
               derive_state(socket.assigns, MasterStatus.get_state(), list_rips(scope))
             )}

          {:error, _reason} ->
            {:noreply, put_flash(socket, :error, "This rip can no longer be cancelled.")}
        end
    end
  end

  # ── State Derivation ──────────────────────────────────────────

  defp derive_state(old_state, state, rips) do
    old_state = old_state || %{}
    summary = StatusSummary.from_master_status(state, rips)

    summary
    |> Map.merge(%{
      open_panel: open_panel(old_state, summary.drive_status),
      rips: rips
    })
    |> schedule_close_panel(old_state)
  end

  defp list_rips(nil), do: []
  defp list_rips(scope), do: Media.list_rips(scope)

  defp toggle_panel(socket, panel) do
    new_panel = if socket.assigns.open_panel == panel, do: nil, else: panel
    {:noreply, assign(socket, open_panel: new_panel)}
  end

  # ── Flyout auto-open / auto-close ─────────────────────────────

  defp open_panel(nil, drive_status) do
    if drive_status in [:scanning, :disc_scanning], do: :drive, else: nil
  end

  defp open_panel(old_state, drive_status) do
    if drive_status in [:scanning, :disc_scanning] and
         Map.get(old_state, :drive_status) not in [:scanning, :disc_scanning] do
      :drive
    else
      Map.get(old_state, :open_panel)
    end
  end

  defp schedule_close_panel(%{drive_status: _status} = state, nil), do: state

  defp schedule_close_panel(
         %{drive_status: status} = state,
         %{drive_status: old_status}
       )
       when status in [:success, :cancelled, :error] and
              old_status in [:scanning, :disc_scanning] do
    Process.send_after(self(), :close_panel, 3_000)
    state
  end

  defp schedule_close_panel(state, _old_state), do: state

  # ── Render ────────────────────────────────────────────────────

  @impl true
  def render(assigns) do
    ~H"""
    <footer id="status-bar-controls">
      <%= if @open_panel == :drive do %>
        <.drive_flyout
          drive_status={@drive_status}
          drive_label={@drive_label}
          drive_subtext={@drive_subtext}
          drive_current_progress={@drive_current_progress}
          drive_overall_progress={@drive_overall_progress}
          drive_show_overall?={@drive_show_overall?}
          drive_cancellable?={@drive_cancellable?}
        />
      <% end %>
      <%= if @open_panel == :rip do %>
        <.rip_flyout
          active_rip={@active_rip}
          rip_status={@rip_status}
          rip_label={@rip_label}
          rip_subtext={@rip_subtext}
          rip_progress={@rip_progress}
          rip_cancellable?={@rip_cancellable?}
        />
      <% end %>
      <div class="flex items-center bg-base-300 border-t border-base-content/20">
        <.bar_section
          panel={:drive}
          open_panel={@open_panel}
          icon_name="hero-circle-stack"
          label="Drive"
          subtext={@drive_subtext}
          dot_class={drive_dot_class(@drive_status)}
          animate_dot?={@drive_status in [:scanning, :disc_scanning]}
          show_spinner?={@drive_spinning?}
        />
        <div class="w-px h-6 md:h-8 bg-base-content/10 shrink-0" />
        <.bar_section
          panel={:rip}
          open_panel={@open_panel}
          icon_name="hero-film"
          label="Rip"
          subtext={@rip_subtext}
          dot_class={rip_dot_class(@rip_status)}
          animate_dot?={not is_nil(@active_rip)}
          show_spinner?={false}
        />
      </div>
    </footer>
    """
  end

  # ── Function Components ───────────────────────────────────────

  attr :panel, :atom, required: true
  attr :open_panel, :atom, default: nil
  attr :icon_name, :string, required: true
  attr :label, :string, required: true
  attr :subtext, :string, default: ""
  attr :dot_class, :string, required: true
  attr :animate_dot?, :boolean, default: false
  attr :show_spinner?, :boolean, default: false

  def bar_section(assigns) do
    ~H"""
    <button
      class={[
        "flex-1 flex items-center gap-1.5 md:gap-2.5 px-3 md:px-4 py-2 md:py-2.5",
        "cursor-pointer hover:bg-base-200/50 transition-colors",
        @open_panel == @panel && "bg-base-200/70"
      ]}
      phx-click="toggle_panel"
      phx-value-panel={@panel}
      aria-expanded={@open_panel == @panel}
    >
      <.icon name={@icon_name} class="size-4 md:size-5 text-base-content/60 shrink-0" />
      <span class="text-xs md:text-sm font-medium">{@label}</span>
      <span :if={@show_spinner?} class="ml-auto mr-0.5 shrink-0">
        <.spinner variant={:ring} color={:primary} size={:xs} />
      </span>
      <span
        :if={!@show_spinner?}
        class={[
          "size-1.5 md:size-2 rounded-full ml-auto mr-0.5 shrink-0",
          @dot_class,
          @animate_dot? && "animate-pulse"
        ]}
      />
      <span class="hidden md:block text-[10px] md:text-xs text-base-content/50 truncate max-w-[140px] md:max-w-[200px]">
        {@subtext}
      </span>
      <.icon
        name={if @open_panel == @panel, do: "hero-chevron-up", else: "hero-chevron-down"}
        class="size-3 text-base-content/40 shrink-0 hidden md:block"
      />
    </button>
    """
  end

  attr :drive_status, :atom, required: true
  attr :drive_label, :string, required: true
  attr :drive_subtext, :string, default: ""
  attr :drive_current_progress, :any, default: nil
  attr :drive_overall_progress, :any, default: nil
  attr :drive_show_overall?, :boolean, default: false
  attr :drive_cancellable?, :boolean, default: false

  def drive_flyout(assigns) do
    ~H"""
    <div class="bg-base-200 border-t border-base-content/20 px-3 md:px-6 py-3 md:py-4">
      <div class="max-w-4xl mx-auto">
        <div class="flex items-center justify-between mb-2">
          <div class="flex items-center gap-2">
            <span class={["size-2 rounded-full shrink-0", drive_dot_class(@drive_status)]} />
            <span class="text-sm md:text-base font-semibold">Drive</span>
            <.badge variant={drive_badge_variant(@drive_status)} size={:xs}>
              {drive_badge_text(@drive_status)}
            </.badge>
          </div>
          <div class="flex items-center gap-1 md:gap-2">
            <.button
              :if={@drive_cancellable?}
              id="cancel-drive-operation"
              variant={:outline}
              color={:error}
              size={:xs}
              circle?
              phx-click="cancel_drive"
              aria-label="Cancel drive operation"
            >
              <.icon name="hero-x-mark" class="size-3 md:size-3.5" />
            </.button>
            <.button
              variant={:ghost}
              size={:xs}
              circle?
              phx-click="toggle_panel"
              phx-value-panel="drive"
              aria-label="Close panel"
            >
              <.icon name="hero-chevron-down" class="size-3 md:size-3.5" />
            </.button>
          </div>
        </div>
        <p
          :if={@drive_subtext != "" && @drive_cancellable?}
          class="text-xs md:text-sm text-base-content/60 mb-2"
        >
          {@drive_subtext}
        </p>
        <div :if={@drive_cancellable?} class="space-y-2 md:space-y-3">
          <div class="flex items-center gap-2 md:gap-3">
            <span class="text-[10px] md:text-xs text-base-content/50 w-14 md:w-16 text-right shrink-0">
              Current
            </span>
            <div class="flex-1">
              <.progress
                color={:accent}
                value={@drive_current_progress}
                max={100}
                class="w-full"
              />
            </div>
            <span class="text-[10px] md:text-xs text-base-content/50 w-8 md:w-10 text-right shrink-0">
              <%= if @drive_current_progress do %>
                {format_pct_display(@drive_current_progress)}%
              <% end %>
            </span>
          </div>
          <div :if={@drive_show_overall?} class="flex items-center gap-2 md:gap-3">
            <span class="text-[10px] md:text-xs text-base-content/50 w-14 md:w-16 text-right shrink-0">
              Overall
            </span>
            <div class="flex-1">
              <.progress
                color={:primary}
                value={@drive_overall_progress}
                max={100}
                class="w-full"
              />
            </div>
            <span class="text-[10px] md:text-xs text-base-content/50 w-8 md:w-10 text-right shrink-0">
              <%= if @drive_overall_progress do %>
                {format_pct_display(@drive_overall_progress)}%
              <% end %>
            </span>
          </div>
        </div>
        <p :if={!@drive_cancellable?} class="text-sm md:text-base text-base-content/60">
          <%= case @drive_status do %>
            <% :success -> %>
              Drive operation completed successfully.
            <% :cancelled -> %>
              Drive operation was cancelled.
            <% :error -> %>
              Drive operation encountered an error.
            <% :idle -> %>
              No active drive operations.
            <% _ -> %>
          <% end %>
        </p>
      </div>
    </div>
    """
  end

  attr :active_rip, :any, default: nil
  attr :rip_status, :atom, required: true
  attr :rip_label, :string, required: true
  attr :rip_subtext, :string, required: true
  attr :rip_progress, :any, default: nil
  attr :rip_cancellable?, :boolean, default: false

  def rip_flyout(assigns) do
    ~H"""
    <div class="bg-base-200 border-t border-base-content/20 px-3 md:px-6 py-3 md:py-4">
      <div class="max-w-4xl mx-auto">
        <div class="flex items-center justify-between mb-2">
          <div class="flex items-center gap-2">
            <span class={["size-2 rounded-full shrink-0", rip_dot_class(@rip_status)]} />
            <span class="text-sm md:text-base font-semibold">Rip</span>
            <.badge variant={rip_badge_variant(@rip_status)} size={:xs}>
              {rip_badge_text(@rip_status)}
            </.badge>
          </div>
          <.button
            variant={:ghost}
            size={:xs}
            circle?
            phx-click="toggle_panel"
            phx-value-panel="rip"
            aria-label="Close panel"
          >
            <.icon name="hero-chevron-down" class="size-3 md:size-3.5" />
          </.button>
        </div>
        <%= if @active_rip do %>
          <div id="status-bar-active-rip" class="space-y-3">
            <.link
              id="status-bar-rip-link"
              navigate={~p"/rips/#{@active_rip.id}"}
              class="flex items-center justify-between gap-3 text-sm font-medium transition-colors hover:text-primary"
            >
              <span class="min-w-0 truncate">{@rip_label}</span>
              <.icon name="hero-chevron-right" class="size-4 shrink-0 text-base-content/40" />
            </.link>
            <p class="text-xs text-base-content/60">{@rip_subtext}</p>
            <div :if={is_number(@rip_progress)} class="flex items-center gap-3">
              <.progress color={:primary} value={@rip_progress} max={100} class="flex-1" />
              <span class="w-10 text-right text-xs text-base-content/55">
                {format_pct_display(@rip_progress)}%
              </span>
            </div>
            <.button
              :if={@rip_cancellable?}
              id="cancel-rip-from-status"
              variant={:outline}
              color={:error}
              size={:xs}
              phx-click="cancel_rip"
            >
              <.icon name="hero-x-mark" class="size-3" /> Cancel rip
            </.button>
          </div>
        <% else %>
          <p id="status-bar-no-active-rip" class="text-sm md:text-base text-base-content/60">
            No active rip jobs.
          </p>
        <% end %>
      </div>
    </div>
    """
  end

  # ── Style helpers ─────────────────────────────────────────────

  defp drive_dot_class(:scanning), do: "bg-primary"
  defp drive_dot_class(:disc_scanning), do: "bg-primary"
  defp drive_dot_class(:success), do: "bg-success"
  defp drive_dot_class(:cancelled), do: "bg-base-content/30"
  defp drive_dot_class(:error), do: "bg-error"
  defp drive_dot_class(:idle), do: "bg-base-content/30"

  defp drive_badge_variant(:scanning), do: :primary
  defp drive_badge_variant(:disc_scanning), do: :primary
  defp drive_badge_variant(:success), do: :success
  defp drive_badge_variant(:cancelled), do: :neutral
  defp drive_badge_variant(:error), do: :error
  defp drive_badge_variant(:idle), do: :ghost

  defp drive_badge_text(:scanning), do: "Running"
  defp drive_badge_text(:disc_scanning), do: "Running"
  defp drive_badge_text(:success), do: "Complete"
  defp drive_badge_text(:cancelled), do: "Cancelled"
  defp drive_badge_text(:error), do: "Error"
  defp drive_badge_text(:idle), do: "Idle"

  defp rip_dot_class(status) when status in [:ripping, :retrying], do: "bg-primary"

  defp rip_dot_class(status) when status in [:pending, :validating_disc, :waiting_for_disc],
    do: "bg-warning"

  defp rip_dot_class(:cancelling), do: "bg-error"
  defp rip_dot_class(:idle), do: "bg-base-content/30"
  defp rip_dot_class(_), do: "bg-base-content/30"

  defp rip_badge_variant(status) when status in [:ripping, :retrying], do: :primary

  defp rip_badge_variant(status) when status in [:pending, :validating_disc, :waiting_for_disc],
    do: :warning

  defp rip_badge_variant(:cancelling), do: :error
  defp rip_badge_variant(:idle), do: :ghost
  defp rip_badge_variant(_), do: :ghost

  defp rip_badge_text(:pending), do: "Queued"
  defp rip_badge_text(:validating_disc), do: "Validating"
  defp rip_badge_text(:waiting_for_disc), do: "Waiting"
  defp rip_badge_text(:ripping), do: "Ripping"
  defp rip_badge_text(:retrying), do: "Retrying"
  defp rip_badge_text(:cancelling), do: "Cancelling"
  defp rip_badge_text(_), do: "Idle"

  def format_pct_display(value) when is_float(value) do
    :erlang.float_to_binary(value, [{:decimals, 0}])
  end

  def format_pct_display(_), do: ""
end
