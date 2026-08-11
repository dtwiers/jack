defmodule JackWeb.HomeLive do
  use JackWeb, :live_view

  alias Jack.MasterStatus
  alias Jack.Media
  alias JackWeb.StatusSummary
  alias Phoenix.PubSub

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      PubSub.subscribe(Jack.PubSub, "master_state")
      Media.subscribe_rips(socket.assigns.current_scope)
    end

    {:ok, assign_dashboard(socket)}
  end

  @impl true
  def handle_info(%MasterStatus{} = state, socket) do
    {:noreply, assign(socket, :status_summary, StatusSummary.from_master_status(state))}
  end

  def handle_info({event, _rip}, socket) when event in [:created, :updated, :deleted] do
    {:noreply, assign_rips(socket)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_scope={@current_scope}
      socket={@socket}
      current_path={@current_path}
      max_width={:wide}
    >
      <.dashboard
        user_email={@current_scope.user.email}
        status_summary={@status_summary}
        rip_stats={@rip_stats}
        recent_rips={@recent_rips}
      />
    </Layouts.app>
    """
  end

  defp assign_dashboard(socket) do
    socket
    |> assign(:status_summary, StatusSummary.from_master_status(MasterStatus.get_state()))
    |> assign_rips()
  end

  defp assign_rips(socket) do
    rips = Media.list_rips(socket.assigns.current_scope)

    socket
    |> assign(:rip_stats, rip_stats(rips))
    |> assign(:recent_rips, Enum.take(rips, 5))
  end

  defp rip_stats(rips) do
    %{
      total: length(rips),
      active:
        Enum.count(
          rips,
          &(&1.status in [
              :pending,
              :validating_disc,
              :waiting_for_disc,
              :ripping,
              :retrying,
              :cancelling
            ])
        ),
      completed: Enum.count(rips, &(&1.status == :completed)),
      failed: Enum.count(rips, &(&1.status in [:failed, :cancelled]))
    }
  end

  attr :user_email, :string, required: true
  attr :status_summary, :map, required: true
  attr :rip_stats, :map, required: true
  attr :recent_rips, :list, required: true

  defp dashboard(assigns) do
    ~H"""
    <div id="home-dashboard" class="space-y-6 pb-6">
      <section class="overflow-hidden rounded-[2rem] border border-base-300/70 bg-[radial-gradient(circle_at_top_left,_color-mix(in_oklab,_var(--color-primary)_24%,_transparent),_transparent_36%),linear-gradient(135deg,_var(--color-base-100)_0%,_color-mix(in_oklab,_var(--color-base-200)_72%,_var(--color-secondary))_100%)] shadow-xl shadow-base-content/5">
        <div class="grid gap-6 px-5 py-7 sm:px-8 lg:grid-cols-[1.2fr_0.8fr] lg:items-end">
          <div class="space-y-4">
            <.badge variant={:primary} size={:sm} icon="hero-command-line">Media Console</.badge>
            <div class="space-y-2">
              <h1 class="font-serif text-4xl tracking-tight text-base-content sm:text-5xl">
                Dashboard
              </h1>
              <p class="max-w-2xl text-base leading-7 text-base-content/70">
                Route operations, monitor disc work, and keep an eye on rip history from one place.
              </p>
            </div>
          </div>
          <div class="rounded-2xl border border-base-300/70 bg-base-100/75 p-4 shadow-sm backdrop-blur">
            <p class="text-xs font-semibold uppercase tracking-[0.18em] text-base-content/45">
              Signed in as
            </p>
            <p class="mt-1 truncate text-sm font-semibold text-base-content">{@user_email}</p>
          </div>
        </div>
      </section>

      <section class="grid gap-4 lg:grid-cols-2">
        <.operation_card
          id="dashboard-drive-card"
          title="Drive"
          icon="hero-circle-stack"
          summary={@status_summary}
        />
        <.encode_card id="dashboard-encode-card" summary={@status_summary} />
      </section>

      <section class="grid gap-4 xl:grid-cols-[0.9fr_1.1fr]">
        <div
          id="dashboard-rip-stats"
          class="rounded-[1.75rem] border border-base-300 bg-base-100 p-5 shadow-sm"
        >
          <div class="flex items-center justify-between gap-3">
            <div>
              <h2 class="text-xl font-semibold">Rip Library</h2>
              <p class="text-sm text-base-content/60">Database-backed job history.</p>
            </div>
            <.link navigate={~p"/rips"} class="btn btn-primary btn-sm">
              View jobs
            </.link>
          </div>
          <div class="mt-5 grid grid-cols-2 gap-3">
            <.stat_tile label="Total" value={@rip_stats.total} accent="text-primary" />
            <.stat_tile label="Active" value={@rip_stats.active} accent="text-info" />
            <.stat_tile label="Complete" value={@rip_stats.completed} accent="text-success" />
            <.stat_tile label="Needs attention" value={@rip_stats.failed} accent="text-error" />
          </div>
        </div>

        <div class="rounded-[1.75rem] border border-base-300 bg-base-100 p-5 shadow-sm">
          <div class="flex items-center justify-between gap-3">
            <div>
              <h2 class="text-xl font-semibold">Recent Rips</h2>
              <p class="text-sm text-base-content/60">Latest database entries.</p>
            </div>
            <.link navigate={~p"/ripper"} class="btn btn-ghost btn-sm">
              Open ripper
            </.link>
          </div>
          <div class="mt-4 divide-y divide-base-300/70">
            <p :if={@recent_rips == []} class="py-8 text-center text-sm text-base-content/55">
              No rip jobs yet. Scan a disc to start building the library.
            </p>
            <.link
              :for={rip <- @recent_rips}
              id={"dashboard-rip-#{rip.id}"}
              navigate={~p"/rips/#{rip.id}"}
              class="flex items-center justify-between gap-4 py-3 transition hover:text-primary"
            >
              <span class="min-w-0">
                <span class="block truncate text-sm font-semibold">{rip.disc_name}</span>
                <span
                  id={"dashboard-rip-activity-#{rip.id}"}
                  class="block truncate text-xs text-base-content/55"
                >
                  {rip_activity_label(rip)}
                </span>
              </span>
              <span class="flex shrink-0 items-center gap-2">
                <span
                  :if={is_number(rip_progress(rip))}
                  id={"dashboard-rip-progress-#{rip.id}"}
                  class="text-xs text-base-content/55"
                >
                  {rip_progress(rip)}%
                </span>
                <.badge variant={rip_status_variant(rip.status)} size={:xs}>
                  {rip_status_label(rip.status)}
                </.badge>
              </span>
            </.link>
          </div>
        </div>
      </section>

      <section class="grid gap-4 md:grid-cols-2 xl:grid-cols-4">
        <.route_card
          title="Ripper"
          text="Scan drives and prepare disc jobs."
          icon="hero-circle-stack"
          navigate={~p"/ripper"}
        />
        <.route_card
          title="Rip Jobs"
          text="Review progress and completed files."
          icon="hero-film"
          navigate={~p"/rips"}
        />
        <.route_card
          title="Settings"
          text="Manage account and identity providers."
          icon="hero-cog-6-tooth"
          navigate={~p"/users/settings"}
        />
        <.route_card
          title="Encoding"
          text="Queue controls coming soon."
          icon="hero-cpu-chip"
          disabled?
        />
      </section>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :icon, :string, required: true
  attr :summary, :map, required: true

  defp operation_card(assigns) do
    ~H"""
    <article id={@id} class="rounded-[1.75rem] border border-base-300 bg-base-100 p-5 shadow-sm">
      <div class="flex items-start justify-between gap-4">
        <div class="space-y-2">
          <div class="flex items-center gap-2">
            <.icon name={@icon} class="size-5 text-primary" />
            <h2 class="text-xl font-semibold">{@title}</h2>
          </div>
          <p class="text-sm text-base-content/60">{@summary.drive_label}</p>
        </div>
        <.badge variant={drive_badge_variant(@summary.drive_status)} size={:xs}>
          {drive_status_label(@summary.drive_status)}
        </.badge>
      </div>
      <div class="mt-5 space-y-3">
        <.progress
          color={:primary}
          value={drive_progress_value(@summary.drive_status, @summary.drive_current_progress)}
          max={100}
          class="w-full"
        />
        <.progress
          :if={@summary.drive_show_overall?}
          color={:accent}
          value={drive_progress_value(@summary.drive_status, @summary.drive_overall_progress)}
          max={100}
          class="w-full"
        />
        <p class="text-sm text-base-content/55">
          {empty_text(@summary.drive_subtext, "No active drive operations.")}
        </p>
      </div>
    </article>
    """
  end

  attr :id, :string, required: true
  attr :summary, :map, required: true

  defp encode_card(assigns) do
    ~H"""
    <article id={@id} class="rounded-[1.75rem] border border-base-300 bg-base-100 p-5 shadow-sm">
      <div class="flex items-start justify-between gap-4">
        <div class="space-y-2">
          <div class="flex items-center gap-2">
            <.icon name="hero-cpu-chip" class="size-5 text-secondary" />
            <h2 class="text-xl font-semibold">Encode</h2>
          </div>
          <p class="text-sm text-base-content/60">{@summary.encode_label}</p>
        </div>
        <.badge variant={:ghost} size={:xs}>Placeholder</.badge>
      </div>
      <div class="mt-5 rounded-2xl border border-dashed border-base-300 bg-base-200/40 p-4 text-sm text-base-content/60">
        Encoding queue controls will land here when encoder state is implemented.
      </div>
    </article>
    """
  end

  attr :label, :string, required: true
  attr :value, :integer, required: true
  attr :accent, :string, required: true

  defp stat_tile(assigns) do
    ~H"""
    <div class="rounded-2xl border border-base-300/70 bg-base-200/45 p-4">
      <p class="text-xs font-semibold uppercase tracking-[0.16em] text-base-content/45">{@label}</p>
      <p class={["mt-2 text-3xl font-bold", @accent]}>{@value}</p>
    </div>
    """
  end

  attr :title, :string, required: true
  attr :text, :string, required: true
  attr :icon, :string, required: true
  attr :navigate, :string, default: nil
  attr :disabled?, :boolean, default: false

  defp route_card(assigns) do
    ~H"""
    <%= if @disabled? do %>
      <div class="rounded-[1.5rem] border border-dashed border-base-300 bg-base-100/60 p-5 opacity-75">
        <.route_card_inner title={@title} text={@text} icon={@icon} />
      </div>
    <% else %>
      <.link
        navigate={@navigate}
        class="group rounded-[1.5rem] border border-base-300 bg-base-100 p-5 shadow-sm transition duration-200 hover:-translate-y-0.5 hover:border-primary/30 hover:shadow-lg hover:shadow-base-content/5"
      >
        <.route_card_inner title={@title} text={@text} icon={@icon} />
      </.link>
    <% end %>
    """
  end

  attr :title, :string, required: true
  attr :text, :string, required: true
  attr :icon, :string, required: true

  defp route_card_inner(assigns) do
    ~H"""
    <div class="flex items-center gap-3">
      <span class="flex size-10 items-center justify-center rounded-2xl bg-primary/10 text-primary transition group-hover:bg-primary group-hover:text-primary-content">
        <.icon name={@icon} class="size-5" />
      </span>
      <div>
        <h3 class="font-semibold">{@title}</h3>
        <p class="mt-1 text-sm leading-5 text-base-content/60">{@text}</p>
      </div>
    </div>
    """
  end

  defp empty_text("", fallback), do: fallback
  defp empty_text(nil, fallback), do: fallback
  defp empty_text(text, _fallback), do: text

  defp drive_status_label(:scanning), do: "Running"
  defp drive_status_label(:disc_scanning), do: "Running"
  defp drive_status_label(:success), do: "Complete"
  defp drive_status_label(:cancelled), do: "Cancelled"
  defp drive_status_label(:error), do: "Error"
  defp drive_status_label(:idle), do: "Idle"

  defp drive_badge_variant(:scanning), do: :primary
  defp drive_badge_variant(:disc_scanning), do: :primary
  defp drive_badge_variant(:success), do: :success
  defp drive_badge_variant(:cancelled), do: :neutral
  defp drive_badge_variant(:error), do: :error
  defp drive_badge_variant(:idle), do: :ghost

  defp drive_progress_value(status, nil) when status in [:success], do: 100
  defp drive_progress_value(status, nil) when status in [:idle, :cancelled, :error], do: 0
  defp drive_progress_value(_status, value), do: value

  defp rip_status_variant(:completed), do: :success
  defp rip_status_variant(:ripping), do: :info
  defp rip_status_variant(:pending), do: :warning
  defp rip_status_variant(:validating_disc), do: :warning
  defp rip_status_variant(:waiting_for_disc), do: :warning
  defp rip_status_variant(:retrying), do: :info
  defp rip_status_variant(:cancelling), do: :error
  defp rip_status_variant(:failed), do: :error
  defp rip_status_variant(:cancelled), do: :neutral
  defp rip_status_variant(_), do: :ghost

  defp rip_status_label(:pending), do: "Pending"
  defp rip_status_label(:validating_disc), do: "Validating disc"
  defp rip_status_label(:waiting_for_disc), do: "Waiting for disc"
  defp rip_status_label(:ripping), do: "Ripping"
  defp rip_status_label(:retrying), do: "Retrying"
  defp rip_status_label(:cancelling), do: "Cancelling"
  defp rip_status_label(:completed), do: "Completed"
  defp rip_status_label(:failed), do: "Failed"
  defp rip_status_label(:cancelled), do: "Cancelled"
  defp rip_status_label(_), do: "Unknown"

  defp rip_activity_label(rip) do
    task = rip.current_task || rip.overall_task
    attempt = if rip.current_attempt, do: "Attempt #{rip.current_attempt}", else: nil

    cond do
      task && attempt -> "#{task} - #{attempt}"
      task -> task
      attempt -> attempt
      true -> rip.title_name || "Untitled"
    end
  end

  defp rip_progress(rip), do: rip.overall_progress_percent || rip.current_progress_percent
end
