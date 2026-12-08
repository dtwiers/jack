defmodule JackWeb.IdentityLive do
  use JackWeb, :live_view

  alias Jack.Media
  alias Jack.MediaIdentity
  alias Jack.MediaIdentity.{IdentityDetail, Search}
  require Logger

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assign_defaults(socket)}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    action = socket.assigns.live_action

    case MediaIdentity.resolve_target(socket.assigns.current_scope, action, params) do
      {:ok, target} ->
        if connected?(socket) do
          Media.subscribe_rips(socket.assigns.current_scope)
        end

        socket =
          socket
          |> assign(:target, target)
          |> assign(:filename_form, build_filename_form(target.record.desired_filename))
          |> assign(:current_identity, target.current_identity)
          |> assign(:selected_detail, nil)
          |> assign(:searching?, false)
          |> assign(:confirming?, false)
          |> assign(:manual_override?, true)
          |> assign(:provider_statuses, %{})
          |> assign(:identity_form, nil)
          |> stream(:results, [], reset: true)

        {:noreply, socket}

      {:error, :unresolved_target} ->
        socket =
          socket
          |> put_flash(:error, "Could not identify the target record.")
          |> push_navigate(to: ~p"/rips")

        {:noreply, socket}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_scope={@current_scope}
      socket={@socket}
      current_path={@current_path}
    >
      <div class="space-y-6 pb-6">
        <.target_card target={@target} />
        <.filename_override_section form={@filename_form} />
        <.current_lock :if={@current_identity} identity={@current_identity} />
        <.search_section
          target={@target}
          searching?={@searching?}
          provider_statuses={@provider_statuses}
          search_message={@search_message}
          results={@streams.results}
        />
        <.confirm_identity_section
          :if={@selected_detail}
          selected_detail={@selected_detail}
          identity_form={@identity_form}
        />
        <.manual_override_section manual_override?={@manual_override?} />
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def handle_event("search", %{"search" => params}, socket) do
    query = params["query"] || ""
    media_kind = parse_media_kind(params["media_kind"])
    refresh? = params["refresh"] == "true"

    search = %Search{query: query, media_kind: media_kind, refresh?: refresh?}

    {:noreply,
     socket
     |> assign(:searching?, true)
     |> assign(:provider_statuses, %{})
     |> stream(:results, [], reset: true)
     |> start_async(:identity_search, fn -> MediaIdentity.search(search) end)}
  end

  @impl true
  def handle_event(
        "select_result",
        %{"source" => source, "source-id" => source_id, "media-kind" => media_kind},
        socket
      ) do
    source_atom = String.to_existing_atom(source)
    media_kind_atom = String.to_existing_atom(media_kind)

    socket =
      socket
      |> assign(:confirming?, true)
      |> assign(:selected_detail, nil)
      |> assign(:identity_form, nil)
      |> start_async(:identity_detail, fn ->
        MediaIdentity.detail(source_atom, source_id, media_kind_atom)
      end)

    {:noreply, socket}
  end

  @impl true
  def handle_event("lock_identity", %{"identity" => params}, socket) do
    %{target: target, selected_detail: detail} = socket.assigns

    identity_attrs = build_identity_attrs(detail, params)

    case MediaIdentity.lock_target_identity(socket.assigns.current_scope, target, identity_attrs) do
      {:ok, _rip} ->
        # Re-resolve target to get fresh identity data
        {:ok, refreshed_target} =
          MediaIdentity.resolve_target(
            socket.assigns.current_scope,
            socket.assigns.live_action,
            %{"type" => "new_rip", "id" => to_string(target.id)}
          )

        {:noreply,
         socket
         |> assign(:target, refreshed_target)
         |> assign(:current_identity, refreshed_target.current_identity)
         |> assign(:confirming?, false)
         |> assign(:selected_detail, nil)
         |> assign(:identity_form, nil)
         |> stream(:results, [], reset: true)
         |> put_flash(:info, "Identity locked successfully!")}

      {:error, {:desired_filename_failed, _reason}} ->
        {:ok, refreshed_target} =
          MediaIdentity.resolve_target(
            socket.assigns.current_scope,
            socket.assigns.live_action,
            %{"type" => "new_rip", "id" => to_string(target.id)}
          )

        {:noreply,
         socket
         |> assign(:target, refreshed_target)
         |> assign(:current_identity, refreshed_target.current_identity)
         |> put_flash(:error, "Identity saved, but could not apply the desired filename.")}

      {:error, _changeset} ->
        {:noreply,
         socket
         |> put_flash(:error, "Could not lock identity.")}
    end
  end

  @impl true
  def handle_event("manual_lock", %{"manual" => params}, socket) do
    source = String.to_existing_atom(params["source"])
    media_kind = String.to_existing_atom(params["media_kind"])

    identity_attrs = %{
      source: source,
      source_id: params["source_id"],
      media_kind: media_kind,
      metadata: %{
        content_kind: params["content_kind"],
        season_number: parse_int(params["season_number"]),
        episode_number: parse_int(params["episode_number"])
      }
    }

    case MediaIdentity.lock_target_identity(
           socket.assigns.current_scope,
           socket.assigns.target,
           identity_attrs
         ) do
      {:ok, _rip} ->
        {:ok, refreshed_target} =
          MediaIdentity.resolve_target(
            socket.assigns.current_scope,
            socket.assigns.live_action,
            %{"type" => "new_rip", "id" => to_string(socket.assigns.target.id)}
          )

        {:noreply,
         socket
         |> assign(:target, refreshed_target)
         |> assign(:current_identity, refreshed_target.current_identity)
         |> assign(:manual_override?, true)
         |> stream(:results, [], reset: true)
         |> put_flash(:info, "Identity locked manually!")}

      {:error, {:desired_filename_failed, _reason}} ->
        {:ok, refreshed_target} =
          MediaIdentity.resolve_target(
            socket.assigns.current_scope,
            socket.assigns.live_action,
            %{"type" => "new_rip", "id" => to_string(socket.assigns.target.id)}
          )

        {:noreply,
         socket
         |> assign(:target, refreshed_target)
         |> assign(:current_identity, refreshed_target.current_identity)
         |> put_flash(:error, "Identity saved, but could not apply the desired filename.")}

      {:error, _changeset} ->
        {:noreply,
         socket
         |> put_flash(:error, "Could not lock identity manually.")}
    end
  end

  def handle_event("save_filename", %{"filename" => %{"desired_filename" => filename}}, socket) do
    target = socket.assigns.target

    case Media.set_desired_filename(socket.assigns.current_scope, target.record, filename) do
      {:ok, _rip} ->
        {:ok, refreshed_target} =
          MediaIdentity.resolve_target(
            socket.assigns.current_scope,
            socket.assigns.live_action,
            %{"type" => "new_rip", "id" => to_string(target.id)}
          )

        {:noreply,
         socket
         |> assign(:target, refreshed_target)
         |> assign(:filename_form, build_filename_form(refreshed_target.record.desired_filename))
         |> put_flash(:info, "Desired filename saved.")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply,
         socket
         |> assign(:filename_form, to_form(changeset, as: :filename))
         |> put_flash(:error, "Use a base filename without path separators or the .mkv suffix.")}

      {:error, {:desired_filename_failed, _reason}} ->
        {:ok, refreshed_target} =
          MediaIdentity.resolve_target(
            socket.assigns.current_scope,
            socket.assigns.live_action,
            %{"type" => "new_rip", "id" => to_string(target.id)}
          )

        {:noreply,
         socket
         |> assign(:target, refreshed_target)
         |> assign(:filename_form, build_filename_form(refreshed_target.record.desired_filename))
         |> put_flash(:error, "Saved the name, but could not rename the completed file.")}

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Could not save the desired filename.")}
    end
  end

  @impl true
  def handle_event("toggle_manual", _params, socket) do
    {:noreply, assign(socket, :manual_override?, not socket.assigns.manual_override?)}
  end

  @impl true
  def handle_event("cancel_identity", _params, socket) do
    {:noreply,
     socket
     |> assign(:confirming?, false)
     |> assign(:selected_detail, nil)
     |> assign(:identity_form, nil)}
  end

  @impl true
  def handle_async(:identity_search, {:ok, {:ok, payload}}, socket) do
    {:noreply,
     socket
     |> assign(:searching?, false)
     |> assign(:provider_statuses, payload.provider_statuses)
     |> assign(:search_message, if(payload.results == [], do: "No results found.", else: nil))
     |> stream(:results, payload.results, reset: true)}
  end

  def handle_async(:identity_search, {:ok, {:error, :blank_query}}, socket) do
    {:noreply,
     socket
     |> assign(:searching?, false)
     |> assign(:search_message, "Please enter a search query.")
     |> stream(:results, [], reset: true)}
  end

  def handle_async(:identity_search, {:ok, {:error, reason}}, socket) do
    {:noreply,
     socket
     |> assign(:searching?, false)
     |> assign(:search_message, "Search failed: #{inspect(reason)}")
     |> stream(:results, [], reset: true)}
  end

  def handle_async(:identity_search, {:exit, _reason}, socket) do
    {:noreply,
     socket
     |> assign(:searching?, false)
     |> assign(:search_message, "Search process exited unexpectedly.")
     |> stream(:results, [], reset: true)}
  end

  def handle_async(:identity_detail, {:ok, {:ok, detail}}, socket) do
    {:noreply,
     socket
     |> assign(:selected_detail, detail)
     |> assign(:identity_form, build_identity_form(detail))}
  end

  def handle_async(:identity_detail, {:ok, {:error, reason}}, socket) do
    {:noreply,
     socket
     |> assign(:confirming?, false)
     |> put_flash(:error, "Could not load detail: #{inspect(reason)}")}
  end

  def handle_async(:identity_detail, {:exit, reason}, socket) do
    Logger.error("Identity detail lookup exited: #{inspect(reason)}")

    {:noreply,
     socket
     |> assign(:confirming?, false)
     |> put_flash(:error, "Detail lookup failed unexpectedly.")}
  end

  @impl true
  def handle_info({event, _rip}, socket) when event in [:created, :updated, :deleted] do
    {:noreply, socket}
  end

  defp assign_defaults(socket) do
    socket
    |> assign(:target, nil)
    |> assign(:current_identity, nil)
    |> assign(:selected_detail, nil)
    |> assign(:searching?, false)
    |> assign(:confirming?, false)
    |> assign(:manual_override?, false)
    |> assign(:provider_statuses, %{})
    |> assign(:identity_form, nil)
    |> assign(:filename_form, nil)
    |> assign(:search_message, "Enter a search query to find media.")
    |> stream_configure(:results, dom_id: fn r -> "result-#{r.source}-#{r.source_id}" end)
    |> stream(:results, [], reset: true)
  end

  defp parse_media_kind("movie"), do: :movie
  defp parse_media_kind("series"), do: :series
  defp parse_media_kind("episode"), do: :episode
  defp parse_media_kind(_), do: :any

  defp build_search_form(target) do
    to_form(
      %{
        "query" => target.default_query || "",
        "media_kind" => "any",
        "refresh" => "false"
      },
      as: :search
    )
  end

  defp build_filename_form(desired_filename) do
    to_form(%{"desired_filename" => desired_filename || ""}, as: :filename)
  end

  defp search_media_kind_options do
    [
      {"Any", "any"},
      {"Movie", "movie"},
      {"Series", "series"},
      {"Episode", "episode"}
    ]
  end

  defp parse_int(nil), do: nil
  defp parse_int(""), do: nil
  defp parse_int(s) when is_binary(s), do: String.to_integer(s)

  defp build_identity_form(%IdentityDetail{} = detail) do
    default_content_kind =
      case detail.media_kind do
        :movie -> "movie"
        :series -> "episode"
        :episode -> "episode"
        _ -> "movie"
      end

    to_form(
      %{
        "content_kind" => default_content_kind,
        "season_number" => "",
        "episode_number" => "",
        "part_number" => "",
        "part_count" => "",
        "extra_kind" => "",
        "extra_title" => ""
      },
      as: :identity
    )
  end

  defp build_identity_attrs(detail, params) do
    jellyfin_fields = %{
      content_kind: params["content_kind"],
      season_number: parse_int(params["season_number"]),
      episode_number: parse_int(params["episode_number"]),
      part_number: parse_int(params["part_number"]),
      part_count: parse_int(params["part_count"]),
      extra_kind: params["extra_kind"],
      extra_title: params["extra_title"]
    }

    # Merge detail jellyfin fields with user-entered fields
    merged_jellyfin =
      detail.jellyfin
      |> Map.merge(jellyfin_fields)
      |> Map.reject(fn {_k, v} -> is_nil(v) or v == "" end)

    metadata = Map.put(detail.raw || %{}, :jellyfin, merged_jellyfin)

    %{
      source: detail.source,
      source_id: detail.source_id,
      media_kind: detail.media_kind,
      metadata: metadata
    }
  end

  defp content_kind_options(:movie) do
    ["movie", "movie_part", "extra"]
  end

  defp content_kind_options(_) do
    ["episode", "special", "extra"]
  end

  defp extra_kind_options do
    [
      "",
      "behind_the_scenes",
      "deleted_scene",
      "interview",
      "scene",
      "sample",
      "short",
      "featurette",
      "clip",
      "other",
      "trailer",
      "theme_music",
      "backdrop"
    ]
  end

  attr :target, Jack.MediaIdentity.Target, required: true
  attr :searching?, :boolean, required: true
  attr :provider_statuses, :map, required: true
  attr :search_message, :string, required: true
  attr :results, :any, required: true

  defp search_section(assigns) do
    ~H"""
    <section class="rounded-xl border border-base-300 bg-base-100 shadow-sm">
      <div class="px-5 py-6 sm:px-8 sm:py-8">
        <h2 class="mb-4 text-lg font-semibold">Search Media Identity</h2>

        <% search_form = build_search_form(@target) %>

        <.form for={search_form} id="identity-search-form" phx-submit="search">
          <div class="flex flex-col gap-4 sm:flex-row sm:items-end">
            <div class="flex-1">
              <.input
                field={search_form[:query]}
                id="identity-query"
                type="text"
                placeholder="Search by title..."
                required
              />
            </div>

            <div class="w-full sm:w-40">
              <.input
                field={search_form[:media_kind]}
                type="select"
                id="identity-media-kind"
                options={search_media_kind_options()}
              />
            </div>

            <.button
              id="identity-search-submit"
              type="submit"
              variant={:active}
              loading?={@searching?}
              icon="hero-magnifying-glass"
            >
              Search
            </.button>
          </div>

          <div class="mt-3 flex items-center gap-2">
            <input type="hidden" name="search[refresh]" value="false" />
            <label class="flex items-center gap-2 text-sm">
              <input
                type="checkbox"
                name="search[refresh]"
                value="true"
                class="checkbox checkbox-sm"
              />
              <span>Bypass cache</span>
            </label>
          </div>
        </.form>

        <.provider_statuses statuses={@provider_statuses} />
        <.search_results results={@results} search_message={@search_message} />
      </div>
    </section>
    """
  end

  attr :results, :any, required: true
  attr :search_message, :string, required: true

  defp search_results(assigns) do
    ~H"""
    <div id="identity-results" phx-update="stream" class="mt-6 space-y-4">
      <div
        id="identity-results-empty"
        class="hidden only:block py-8 text-center text-base-content/50"
      >
        {@search_message}
      </div>
      <.search_result :for={{id, result} <- @results} id={id} result={result} />
    </div>
    """
  end

  attr :id, :string, required: true
  attr :result, Jack.MediaIdentity.SearchResult, required: true

  defp search_result(assigns) do
    ~H"""
    <article id={@id} class="flex flex-col gap-4 rounded-lg border border-base-300 p-4 sm:flex-row">
      <div :if={@result.poster_url} class="shrink-0">
        <img src={@result.poster_url} alt={@result.title} class="h-32 w-24 rounded object-cover" />
      </div>
      <div class="flex flex-1 flex-col gap-2">
        <div class="flex items-start justify-between gap-2">
          <div>
            <h3 class="font-semibold">{@result.title}</h3>
            <div class="flex flex-wrap gap-2 text-sm text-base-content/60">
              <.badge variant={:primary}>{@result.source}</.badge>
              <.badge variant={:ghost}>{@result.media_kind}</.badge>
              <span :if={@result.year}>({@result.year})</span>
            </div>
          </div>
          <.button
            variant={:outline}
            color={:primary}
            size={:sm}
            phx-click="select_result"
            phx-value-source={@result.source}
            phx-value-source-id={@result.source_id}
            phx-value-media-kind={@result.media_kind}
          >
            Select
          </.button>
        </div>
        <p :if={@result.overview} class="line-clamp-2 text-sm text-base-content/60">
          {@result.overview}
        </p>
        <a
          :if={@result.source_url}
          href={@result.source_url}
          target="_blank"
          class="text-xs text-primary/70 hover:text-primary"
        >
          View on source site &nearr;
        </a>
      </div>
    </article>
    """
  end

  attr :selected_detail, IdentityDetail, required: true
  attr :identity_form, :any, default: nil

  defp confirm_identity_section(assigns) do
    ~H"""
    <section class="rounded-xl border border-base-300 bg-base-100 shadow-sm">
      <div class="px-5 py-6 sm:px-8 sm:py-8">
        <h2 class="mb-4 text-lg font-semibold">Confirm Identity</h2>
        <.selected_detail_summary detail={@selected_detail} />

        <% identity_form = @identity_form || build_identity_form(@selected_detail) %>

        <.form for={identity_form} id="identity-confirm-form" phx-submit="lock_identity">
          <.identity_fields form={identity_form} detail={@selected_detail} />

          <div class="mt-6 flex gap-3">
            <.button type="submit" variant={:active} color={:success}>
              Lock Identity
            </.button>
            <.button type="button" variant={:ghost} phx-click="cancel_identity">
              Cancel
            </.button>
          </div>
        </.form>
      </div>
    </section>
    """
  end

  attr :detail, IdentityDetail, required: true

  defp selected_detail_summary(assigns) do
    ~H"""
    <div class="mb-4 flex gap-4">
      <div :if={@detail.poster_url}>
        <img src={@detail.poster_url} alt={@detail.title} class="h-40 w-28 rounded object-cover" />
      </div>
      <div class="space-y-1">
        <h3 class="font-semibold">{@detail.title}</h3>
        <div class="flex flex-wrap gap-2 text-sm">
          <.badge variant={:primary}>{@detail.source}</.badge>
          <.badge variant={:ghost}>{@detail.media_kind}</.badge>
          <span :if={@detail.year}>({@detail.year})</span>
        </div>
        <p class="text-sm text-base-content/60">ID: {@detail.source_id}</p>
      </div>
    </div>
    """
  end

  attr :form, :any, required: true
  attr :detail, IdentityDetail, required: true

  defp identity_fields(assigns) do
    ~H"""
    <div class="grid grid-cols-1 gap-4 sm:grid-cols-2">
      <.input
        field={@form[:content_kind]}
        type="select"
        label="Content Kind"
        options={content_kind_options(@detail.media_kind)}
      />
      <.input field={@form[:season_number]} type="number" label="Season Number" />
      <.input field={@form[:episode_number]} type="number" label="Episode Number" />
      <.input field={@form[:part_number]} type="number" label="Part Number" />
      <.input field={@form[:part_count]} type="number" label="Part Count" />
      <.input
        field={@form[:extra_kind]}
        type="select"
        label="Extra Kind"
        options={extra_kind_options()}
      />
      <.input field={@form[:extra_title]} type="text" label="Extra Title" />
    </div>
    """
  end

  attr :manual_override?, :boolean, required: true

  defp manual_override_section(assigns) do
    ~H"""
    <section class="rounded-xl border border-base-300 bg-base-100 shadow-sm">
      <div class="px-5 py-6 sm:px-8 sm:py-8">
        <button
          type="button"
          phx-click="toggle_manual"
          class="text-sm text-primary/70 hover:text-primary"
        >
          {if @manual_override?, do: "Hide", else: "Show"} manual override
        </button>

        <div :if={@manual_override?} class="mt-4">
          <.manual_override_form />
        </div>
      </div>
    </section>
    """
  end

  defp manual_override_form(assigns) do
    form =
      to_form(
        %{
          "source" => "imdb",
          "source_id" => "",
          "media_kind" => "movie",
          "content_kind" => "movie"
        },
        as: :manual
      )

    assigns = assign(assigns, :form, form)

    ~H"""
    <.form
      for={@form}
      id="identity-manual-form"
      phx-submit="manual_lock"
    >
      <div class="grid grid-cols-1 gap-4 sm:grid-cols-3">
        <.input
          field={@form[:source]}
          type="select"
          label="Source"
          options={~w(imdb tmdb tvdb)}
        />
        <.input
          field={@form[:source_id]}
          type="text"
          label="Source ID"
          placeholder="tt1234567 or numeric"
          required
        />
        <.input
          field={@form[:media_kind]}
          type="select"
          label="Media Kind"
          options={~w(movie series episode season special extra)}
        />
      </div>
      <div class="mt-4 grid grid-cols-1 gap-4 sm:grid-cols-3">
        <.input
          field={@form[:content_kind]}
          type="select"
          label="Content Kind"
          options={~w(movie movie_part episode special extra)}
        />
        <.input field={@form[:season_number]} type="number" label="Season Number" />
        <.input field={@form[:episode_number]} type="number" label="Episode Number" />
      </div>
      <div class="mt-6">
        <.button type="submit" variant={:outline} color={:warning}>
          Lock Manually
        </.button>
      </div>
    </.form>
    """
  end

  attr :target, Jack.MediaIdentity.Target, required: true

  defp target_card(assigns) do
    ~H"""
    <section id="identity-target-card" class="rounded-xl border border-base-300 bg-base-100 shadow-sm">
      <div class="px-5 py-6 sm:px-8 sm:py-8">
        <div class="flex flex-col gap-1">
          <p class="text-xs font-semibold uppercase tracking-wider text-base-content/50">
            Rip title
          </p>
          <h2 id="identity-target-title" class="text-xl font-semibold">{@target.title}</h2>
          <p
            :if={@target.subtitle}
            id="identity-target-context"
            class="text-sm text-base-content/60"
          >
            {@target.subtitle}
          </p>
        </div>
        <.link
          navigate={@target.return_path}
          class="mt-2 inline-flex items-center gap-1 text-sm text-primary/70 hover:text-primary"
        >
          &larr; Back to rip
        </.link>
      </div>
    </section>
    """
  end

  attr :form, :any, required: true

  defp filename_override_section(assigns) do
    ~H"""
    <section
      id="identity-filename-override"
      class="rounded-xl border border-warning/25 bg-warning/5 shadow-sm"
    >
      <div class="px-5 py-5 sm:px-8">
        <div class="mb-4">
          <h2 class="font-semibold">Output filename override</h2>
          <p class="mt-1 text-sm text-base-content/65">
            Optional and independent of media identity. Leave blank to keep the current name.
            Jack appends .mkv.
          </p>
        </div>
        <.form for={@form} id="identity-filename-form" phx-submit="save_filename">
          <div class="flex flex-col gap-3 sm:flex-row sm:items-end">
            <div class="flex-1">
              <.input
                field={@form[:desired_filename]}
                id="identity-desired-filename"
                type="text"
                label="Desired filename (without .mkv)"
                placeholder="The Matrix (1999)"
              />
            </div>
            <.button
              id="save-identity-filename"
              type="submit"
              variant={:outline}
              color={:warning}
              phx-disable-with="Saving..."
            >
              Save filename
            </.button>
          </div>
        </.form>
      </div>
    </section>
    """
  end

  attr :identity, :map, required: true

  defp current_lock(assigns) do
    ~H"""
    <section
      id="identity-current-lock"
      class="rounded-xl border border-success/30 bg-success/5 shadow-sm"
    >
      <div class="px-5 py-4 sm:px-8">
        <div class="flex flex-wrap items-center gap-3">
          <.badge variant={:success} inverse>Locked</.badge>
          <span class="text-sm font-medium">{@identity.source}</span>
          <span class="text-sm text-base-content/60">{@identity.source_id}</span>
          <span class="text-sm text-base-content/60">{@identity.media_kind}</span>
        </div>
      </div>
    </section>
    """
  end

  attr :statuses, :map, default: %{}

  defp provider_statuses(assigns) do
    ~H"""
    <div
      :if={@statuses != %{}}
      id="identity-provider-statuses"
      class="mt-4 flex flex-wrap gap-2 text-xs"
    >
      <span
        :for={{source, info} <- @statuses}
        class={[
          "inline-flex items-center gap-1 rounded-full px-2 py-0.5",
          status_class(info.status)
        ]}
      >
        {source}: {info.status}
      </span>
    </div>
    """
  end

  defp status_class(:fresh), do: "bg-success/10 text-success"
  defp status_class(:cached), do: "bg-info/10 text-info"
  defp status_class(:not_configured), do: "bg-base-300/50 text-base-content/50"
  defp status_class(:error), do: "bg-error/10 text-error"
  defp status_class(_), do: "bg-base-300/50 text-base-content/50"
end
