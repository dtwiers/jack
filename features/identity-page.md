# Identity Page Implementation Plan

## Goal

Build a reusable authenticated LiveView that helps a user lock a rip, and later a curated library item, to an external media identity.

The first implementation updates `rips`. Future curation work should reuse the same LiveView and lookup layer while swapping the target resolver/persistence path.

The main output is a DB update containing the identity source and ID, with enough normalized metadata to support the later Jellyfin file-naming task.

## Current App Context

The app is a Phoenix 1.8 application.

Existing authenticated LiveViews are in `lib/jack_web/router.ex` under the existing `live_session :require_authenticated_user` block.

`rips` is currently the only media table. It is represented by `Jack.Media.Rip` and updated through `Jack.Media`.

`Jack.Media` broadcasts rip changes over `user:#{user_id}:rips`.

There are no existing IMDb, OMDb, TMDB, or TVDB clients.

The app already depends on `Req`; use `Req` for all HTTP calls.

The app already depends on `Mox`; use Mox for provider tests. Do not use live external API calls in automated tests.

## Decisions

Use `source` to mean the external identity namespace stored on the record: `:imdb`, `:tmdb`, or `:tvdb`.

Use OMDb as the implementation provider for `:imdb` lookups. OMDb returns IMDb IDs, and Jellyfin uses `[imdbid-...]` identifiers.

Store `media_kind` along with source and ID. TMDB and TVDB IDs are not always meaningful without knowing whether the record is a movie, series, or episode.

Use the query param name `type`, not `target`, for target records.

Add both `/ripper/identify` and `/curate/identify` routes to the same LiveView. Only `/ripper/identify?type=new_rip&id=1234` must work in the first implementation.

Use explicit search by button click only. Do not search on typing.

Use a 30-day DB cache for search and detail calls.

Include a refresh/cache-bust path in the UI.

Use existing core components first. Do not add a new DaisyUI/core component unless the implementation reveals a genuinely reusable primitive.

## Non-Goals For This Feature

Do not implement final Jellyfin renaming.

Do not implement library curation records yet.

Do not auto-detect a perfect title from file names.

Do not build a background worker pipeline.

Do not add new GenServers or Agents for lookup state.

Do not store API keys in the database or repository.

## Routing

Add routes inside the existing authenticated scope in `lib/jack_web/router.ex`:

```elixir
scope "/", JackWeb do
  pipe_through [:browser, :require_authenticated_user]

  live_session :require_authenticated_user,
    on_mount: [{JackWeb.UserAuth, :require_authenticated}] do
    live "/users/settings", UserLive.Settings, :edit
    live "/users/settings/confirm-email/:token", UserLive.Settings, :confirm_email
    live "/ripper", RipperLive, :index
    live "/ripper/identify", IdentityLive, :ripper_identify
    live "/rips", RipJobsLive, :index
    live "/rips/:id", RipDetailLive, :show
    live "/ripper/:drive_index", DiscDetailLive, :show
    live "/curate/identify", IdentityLive, :curate_identify
  end

  get "/rips/:id/video", RipVideoController, :show
  post "/users/update-password", UserSessionController, :update_password
end
```

Important: place `/ripper/identify` before `/ripper/:drive_index`, or Phoenix will treat `identify` as a drive index.

Why this scope: the page updates a user-scoped database record and needs `@current_scope`. It must require authentication and use the existing authenticated `live_session` so `current_scope` is assigned correctly.

Initial supported URL:

```text
/ripper/identify?type=new_rip&id=1234
```

Future curation URL:

```text
/curate/identify?type=library_item&id=5678
```

## Data Model

### Rip Identity Fields

Add identity fields directly to `rips` for the first implementation.

Migration name:

```text
AddIdentityFieldsToRips
```

Fields:

```elixir
alter table(:rips) do
  add :identity_source, :string
  add :identity_source_id, :string
  add :identity_media_kind, :string
  add :identity_metadata, :map, null: false, default: %{}
  add :identity_locked_at, :utc_datetime
end

create index(:rips, [:user_id, :identity_source, :identity_source_id])
```

Schema additions in `Jack.Media.Rip`:

```elixir
field :identity_source, Ecto.Enum, values: [:imdb, :tmdb, :tvdb]

field :identity_media_kind, Ecto.Enum,
  values: [:movie, :series, :episode, :season, :special, :extra]

field :identity_source_id, :string
field :identity_metadata, :map, default: %{}
field :identity_locked_at, :utc_datetime
```

Do not add these fields to the normal `Rip.changeset/3` `cast` list unless needed for normal rip creation/editing. Prefer a dedicated identity changeset or context function so identity locking remains explicit.

### Media Identity Cache

Add a cache table for external API calls.

Migration name:

```text
CreateMediaIdentityCacheEntries
```

Fields:

```elixir
create table(:media_identity_cache_entries) do
  add :cache_key, :string, null: false
  add :source, :string, null: false
  add :operation, :string, null: false
  add :request, :map, null: false
  add :payload, :map, null: false
  add :fetched_at, :utc_datetime, null: false
  add :expires_at, :utc_datetime, null: false

  timestamps(type: :utc_datetime)
end

create unique_index(:media_identity_cache_entries, [:cache_key])
create index(:media_identity_cache_entries, [:source, :operation])
create index(:media_identity_cache_entries, [:expires_at])
```

`operation` values:

```elixir
[:search, :detail, :episode_list, :season_detail]
```

The cache should store normalized payloads, not raw HTTP responses. Keep raw response fragments inside `metadata.raw` only when useful for later debugging.

Cache TTL: 30 days.

Cache bust behavior: a search can be run with `refresh?: true`, which bypasses and replaces matching cache entries.

### TVDB Token Cache

TVDB tokens are valid for one month. Do not login for every uncached TVDB API call.

Add a tiny operational cache table rather than a GenServer:

```elixir
create table(:media_identity_provider_tokens) do
  add :source, :string, null: false
  add :token, :text, null: false
  add :expires_at, :utc_datetime, null: false

  timestamps(type: :utc_datetime)
end

create unique_index(:media_identity_provider_tokens, [:source])
```

Only TVDB needs this initially.

Expire TVDB tokens conservatively at 25 days.

If storing provider tokens in the DB feels too sensitive during implementation, the acceptable first fallback is logging in once per uncached TVDB search/detail operation. Do not add a GenServer just for this.

## Target Resolution

Create a target abstraction for the LiveView so it does not know how every future record persists identity locks.

Suggested files:

```text
lib/jack/media_identity/target.ex
lib/jack/media_identity/targets/rip.ex
```

Suggested target struct:

```elixir
defmodule Jack.MediaIdentity.Target do
  use TypedStruct

  typedstruct enforce: true do
    field :type, atom()
    field :id, integer()
    field :record, struct()
    field :title, String.t()
    field :subtitle, String.t() | nil, default: nil
    field :default_query, String.t()
    field :current_identity, map() | nil, default: nil
    field :return_path, String.t()
  end
end
```

Suggested resolver API:

```elixir
Jack.MediaIdentity.resolve_target(current_scope, route_action, params)
```

Initial behavior:

```elixir
resolve_target(scope, :ripper_identify, %{"type" => "new_rip", "id" => id})
```

This loads `Media.get_rip!(scope, id)` and returns a target.

Default query order for rips:

```elixir
rip.title_name || rip.disc_name || Path.basename(rip.file_path || rip.output_path || "")
```

Persist API:

```elixir
Jack.MediaIdentity.lock_target_identity(current_scope, target, identity_attrs)
```

For `:new_rip`, delegate to:

```elixir
Jack.Media.lock_rip_identity(current_scope, rip, identity_attrs)
```

## Media Context Changes

Add to `Jack.Media`:

```elixir
def lock_rip_identity(%Scope{} = scope, %Rip{} = rip, attrs) do
  true = rip.user_id == scope.user.id

  attrs = %{
    identity_source: attrs.source,
    identity_source_id: attrs.source_id,
    identity_media_kind: attrs.media_kind,
    identity_metadata: attrs.metadata,
    identity_locked_at: DateTime.utc_now(:second)
  }

  with {:ok, rip = %Rip{}} <-
         rip
         |> Rip.identity_changeset(attrs)
         |> Repo.update() do
    broadcast_rip(scope, {:updated, rip})
    {:ok, rip}
  end
end
```

Add `Rip.identity_changeset/2` with validation:

```elixir
@identity_sources [:imdb, :tmdb, :tvdb]
@identity_media_kinds [:movie, :series, :episode, :season, :special, :extra]

def identity_changeset(rip, attrs) do
  rip
  |> cast(attrs, [
    :identity_source,
    :identity_source_id,
    :identity_media_kind,
    :identity_metadata,
    :identity_locked_at
  ])
  |> validate_required([:identity_source, :identity_source_id, :identity_media_kind])
  |> validate_format(:identity_source_id, source_id_regex(attrs))
end
```

Validation rules:

```elixir
:imdb -> ~r/^tt\d+$/
:tmdb -> ~r/^\d+$/
:tvdb -> ~r/^\d+$/
```

Avoid `String.to_atom/1` for user input. Parse sources and media kinds by matching known strings.

## Lookup Context

Create a new context under `lib/jack/media_identity/`.

Suggested modules:

```text
lib/jack/media_identity.ex
lib/jack/media_identity/search.ex
lib/jack/media_identity/search_result.ex
lib/jack/media_identity/identity_detail.ex
lib/jack/media_identity/cache_entry.ex
lib/jack/media_identity/provider.ex
lib/jack/media_identity/request_spec.ex
lib/jack/media_identity/providers/omdb.ex
lib/jack/media_identity/providers/tmdb.ex
lib/jack/media_identity/providers/tvdb.ex
lib/jack/media_identity/provider_token.ex
```

### Search Struct

```elixir
defmodule Jack.MediaIdentity.Search do
  use TypedStruct

  @type media_kind :: :any | :movie | :series | :episode

  typedstruct enforce: true do
    field :query, String.t()
    field :media_kind, media_kind(), default: :any
    field :limit, pos_integer(), default: 10
    field :refresh?, boolean(), default: false
  end
end
```

### Search Result Struct

```elixir
defmodule Jack.MediaIdentity.SearchResult do
  use TypedStruct

  @type source :: :imdb | :tmdb | :tvdb
  @type provider :: :omdb | :tmdb | :tvdb
  @type media_kind :: :movie | :series | :episode

  typedstruct enforce: true do
    field :source, source()
    field :provider, provider()
    field :source_id, String.t()
    field :media_kind, media_kind()
    field :title, String.t()
    field :year, integer() | nil, default: nil
    field :overview, String.t() | nil, default: nil
    field :poster_url, String.t() | nil, default: nil
    field :source_url, String.t()
    field :parent, map() | nil, default: nil
    field :score, number() | nil, default: nil
    field :metadata, map(), default: %{}
  end
end
```

### Identity Detail Struct

```elixir
defmodule Jack.MediaIdentity.IdentityDetail do
  use TypedStruct

  typedstruct enforce: true do
    field :source, atom()
    field :provider, atom()
    field :source_id, String.t()
    field :media_kind, atom()
    field :title, String.t()
    field :year, integer() | nil, default: nil
    field :overview, String.t() | nil, default: nil
    field :poster_url, String.t() | nil, default: nil
    field :source_url, String.t()
    field :jellyfin, map(), default: %{}
    field :raw, map(), default: %{}
  end
end
```

The `jellyfin` map should contain normalized metadata needed later for naming.

Suggested keys:

```elixir
%{
  identifier_tag: "[imdbid-tt1234567]",
  content_kind: :movie | :movie_part | :episode | :special | :extra,
  title: "Movie or Series Title",
  year: 2024,
  series_title: "Series Title",
  series_year: 2024,
  season_number: 1,
  episode_number: 2,
  episode_title: "Episode Title",
  part_number: 1,
  part_count: 2,
  extra_kind: :deleted_scene,
  extra_title: "Deleted scene title"
}
```

Do not require every key. Persist only what is known.

## Provider Behaviour

Create a behaviour so tests can Mox provider calls.

```elixir
defmodule Jack.MediaIdentity.Provider do
  alias Jack.MediaIdentity.{IdentityDetail, Search, SearchResult}

  @callback source() :: :imdb | :tmdb | :tvdb
  @callback provider() :: :omdb | :tmdb | :tvdb
  @callback configured?() :: boolean()
  @callback search(Search.t()) :: {:ok, [SearchResult.t()]} | {:error, term()}
  @callback detail(source_id :: String.t(), media_kind :: atom(), opts :: keyword()) ::
              {:ok, IdentityDetail.t()} | {:error, term()}
  @callback episode_list(series_id :: String.t(), opts :: keyword()) ::
              {:ok, [IdentityDetail.t()]} | {:error, term()}
end
```

For tests, add mocks in `test/test_helper.exs`:

```elixir
Mox.defmock(Jack.MediaIdentity.OmdbMock, for: Jack.MediaIdentity.Provider)
Mox.defmock(Jack.MediaIdentity.TmdbMock, for: Jack.MediaIdentity.Provider)
Mox.defmock(Jack.MediaIdentity.TvdbMock, for: Jack.MediaIdentity.Provider)

Application.put_env(:jack, :media_identity_providers, [
  Jack.MediaIdentity.OmdbMock,
  Jack.MediaIdentity.TmdbMock,
  Jack.MediaIdentity.TvdbMock
])
```

Production provider config:

```elixir
config :jack, :media_identity_providers, [
  Jack.MediaIdentity.Providers.Omdb,
  Jack.MediaIdentity.Providers.Tmdb,
  Jack.MediaIdentity.Providers.Tvdb
]
```

Read API keys at runtime:

```text
OMDB_KEY
TMDB_KEY
TVDB_KEY
```

Provider `configured?/0` returns false if the required key is missing. The UI should show “not configured” instead of treating this as an error.

## Provider Request Mapping

Keep provider-specific API differences easy to inspect.

Each provider module should expose small pure request-builder functions:

```elixir
search_request(%Search{}) :: %RequestSpec{}
detail_request(source_id, media_kind, opts) :: %RequestSpec{}
episode_list_request(series_id, opts) :: %RequestSpec{}
```

Unit test these pure request builders separately from HTTP calls.

Suggested `RequestSpec`:

```elixir
defmodule Jack.MediaIdentity.RequestSpec do
  use TypedStruct

  typedstruct enforce: true do
    field :method, :get | :post
    field :url, String.t()
    field :headers, [{String.t(), String.t()}], default: []
    field :params, map(), default: %{}
    field :json, map() | nil, default: nil
  end
end
```

### OMDb Mapping

Identity source: `:imdb`.

Provider: `:omdb`.

Base URL:

```text
https://www.omdbapi.com/
```

Search:

```text
GET /?apikey=OMDB_KEY&s=<query>&page=1
```

If `media_kind` is known:

```text
movie -> type=movie
series -> type=series
episode -> type=episode
any -> no type param
```

Detail:

```text
GET /?apikey=OMDB_KEY&i=<imdb_id>&plot=full
```

Series season list:

```text
GET /?apikey=OMDB_KEY&i=<series_imdb_id>&Season=<season_number>
```

Episode detail:

```text
GET /?apikey=OMDB_KEY&i=<series_imdb_id>&Season=<season_number>&Episode=<episode_number>&plot=full
```

Normalize OMDb fields:

```text
imdbID -> source_id
Title -> title
Year -> year, parse first four digits when a range exists
Type -> media_kind
Poster -> poster_url, unless value is "N/A"
Plot -> overview
```

Source link:

```text
https://www.imdb.com/title/<imdb_id>/
```

Jellyfin identifier tag:

```text
[imdbid-tt1234567]
```

### TMDB Mapping

Identity source: `:tmdb`.

Provider: `:tmdb`.

Base URL:

```text
https://api.themoviedb.org/3
```

Use `TMDB_KEY` as the v3 API key query param unless implementation confirms it is a bearer token.

Search any:

```text
GET /search/multi?api_key=TMDB_KEY&query=<query>&include_adult=false&page=1
```

Search movie:

```text
GET /search/movie?api_key=TMDB_KEY&query=<query>&include_adult=false&page=1
```

Search series:

```text
GET /search/tv?api_key=TMDB_KEY&query=<query>&include_adult=false&page=1
```

TMDB does not provide useful global episode search. For episodes, search series first, then fetch seasons/episodes from detail calls.

Movie detail:

```text
GET /movie/<id>?api_key=TMDB_KEY
```

Series detail:

```text
GET /tv/<id>?api_key=TMDB_KEY
```

Season detail:

```text
GET /tv/<series_id>/season/<season_number>?api_key=TMDB_KEY
```

Episode detail:

```text
GET /tv/<series_id>/season/<season_number>/episode/<episode_number>?api_key=TMDB_KEY
```

Poster URL:

```text
https://image.tmdb.org/t/p/w342<poster_path>
```

Source links:

```text
movie -> https://www.themoviedb.org/movie/<id>
series -> https://www.themoviedb.org/tv/<id>
episode -> https://www.themoviedb.org/tv/<series_id>/season/<season_number>/episode/<episode_number>
```

Jellyfin identifier tag:

```text
[tmdbid-12345]
```

### TVDB Mapping

Identity source: `:tvdb`.

Provider: `:tvdb`.

Swagger source of truth:

```text
https://thetvdb.github.io/v4-api/swagger.yml
```

Base URL:

```text
https://api4.thetvdb.com/v4
```

Auth:

```text
POST /login
{"apikey": "TVDB_KEY"}
```

Use returned bearer token:

```text
Authorization: Bearer <token>
```

Search:

```text
GET /search?query=<query>&limit=10
```

If `media_kind` is known:

```text
movie -> type=movie
series -> type=series
episode -> search series first, then fetch episodes from the selected series
any -> omit type or search movie and series, depending on API behavior after testing
```

Movie detail:

```text
GET /movies/<id>/extended
```

Series detail:

```text
GET /series/<id>/extended?meta=episodes
```

Series episodes:

```text
GET /series/<id>/episodes/<season-type>?page=0
```

For Jellyfin naming, prefer `season-type=default` unless the detail response clearly indicates another default ordering. The API supports `default`, `official`, `dvd`, `absolute`, `alternate`, and `regional`.

Episode filters:

```text
GET /series/<id>/episodes/default?page=0&season=<season_number>&episodeNumber=<episode_number>
```

Normalize TVDB fields:

```text
id or tvdb_id -> source_id
name/title -> title
year/firstAired -> year
overview -> overview
image/image_url/thumbnail/poster -> poster_url
type -> media_kind
seasonNumber -> season_number
number -> episode_number
```

Source link:

Use TVDB response `url` when present. If absent and `slug` exists, use a TVDB web URL derived from the slug. If neither exists, link to a TVDB search URL.

Jellyfin identifier tag:

```text
[tvdbid-12345]
```

Jellyfin docs note TVDB identifiers are for shows. Avoid locking a movie to TVDB unless the provider returns an explicit movie record and the UI makes the limitation clear.

## Search Aggregation

Public API:

```elixir
Jack.MediaIdentity.search(%Search{})
```

Behavior:

1. Normalize query by trimming whitespace, collapsing repeated spaces, and downcasing for cache keys.
2. Return `{:error, :blank_query}` for blank queries.
3. Load provider modules from `Application.get_env(:jack, :media_identity_providers, default_providers())`.
4. Skip unconfigured providers and return provider status `:not_configured`.
5. For each configured provider, read cache unless `refresh?` is true.
6. Run uncached provider calls concurrently with `Task.async_stream/3` and `timeout: 10_000`.
7. Return partial results if one provider fails.
8. Sort results by source and score/year/title. Do not try to aggressively merge cross-provider duplicates in the first implementation.

Suggested return shape:

```elixir
{:ok,
 %{
   results: [%SearchResult{}],
   provider_statuses: %{
     imdb: %{status: :fresh | :cached | :not_configured | :error, message: nil},
     tmdb: %{status: :fresh | :cached | :not_configured | :error, message: nil},
     tvdb: %{status: :fresh | :cached | :not_configured | :error, message: nil}
   }
 }}
```

Cache key format:

```elixir
term = {:media_identity, source, operation, normalized_request_map}
:crypto.hash(:sha256, :erlang.term_to_binary(term)) |> Base.encode16(case: :lower)
```

Do not use raw maps with non-deterministic key ordering unless they are normalized first.

## Jellyfin Metadata Scope

Jellyfin-supported provider tags from the docs:

```text
[imdbid-tt1234567]
[tmdbid-12345]
[tvdbid-12345]
```

Movie folder/file naming later needs:

```text
Movie Name (year) [metadata provider id]
```

Show naming later needs:

```text
Series Name (year) [metadata provider id]
Season 00
Season 01
Series Name S01E02 Episode Title.mkv
```

Specials use `Season 00`.

Multi-part movies and episodes need part fields:

```text
Movie Name-cd1.mkv
Movie Name-cd2.mkv
Series Name S01E01-part-1.mkv
Series Name S01E01-part-2.mkv
```

Extras need an extra kind. Supported Jellyfin extra folder/suffix categories include:

```elixir
[
  :behind_the_scenes,
  :deleted_scene,
  :interview,
  :scene,
  :sample,
  :short,
  :featurette,
  :clip,
  :other,
  :trailer,
  :theme_music,
  :backdrop
]
```

The identity page does not need to produce the final path, but it should persist enough metadata to make the later renaming page deterministic.

Separate these concepts:

```elixir
identity_media_kind = :movie | :series | :episode
content_kind = :movie | :movie_part | :episode | :special | :extra
```

Examples:

```text
A featurette for a movie may lock to the parent movie identity and store content_kind=:extra, extra_kind=:featurette.
```

```text
A TV special may lock to an episode identity and store content_kind=:special, season_number=0, episode_number=N.
```

```text
A two-file movie may lock to the same movie identity twice and store content_kind=:movie_part with part_number 1 and 2.
```

## LiveView

File:

```text
lib/jack_web/live/identity_live.ex
```

Always render inside:

```heex
<Layouts.app flash={@flash} current_scope={@current_scope} socket={@socket}>
```

Mount behavior:

1. Resolve target from route action and params.
2. If target cannot be resolved, put an error flash and navigate back to `/rips` for `:ripper_identify`.
3. Assign a search form using `to_form/2`.
4. Default query from the target.
5. Do not run a search automatically.
6. Subscribe to `Media.subscribe_rips(current_scope)` for rip targets.

Search form fields:

```text
query
media_kind: any/movie/series/episode
refresh: false/true
```

Key DOM IDs:

```text
identity-target-card
identity-current-lock
identity-search-form
identity-query
identity-media-kind
identity-search-submit
identity-refresh-search
identity-provider-statuses
identity-results
identity-manual-form
```

Search event:

```elixir
handle_event("search", %{"search" => params}, socket)
```

Use `start_async/3` so external API calls do not block the LiveView process:

```elixir
{:noreply,
 socket
 |> assign(:searching?, true)
 |> start_async(:identity_search, fn -> MediaIdentity.search(search) end)}
```

Then handle:

```elixir
handle_async(:identity_search, {:ok, {:ok, payload}}, socket)
handle_async(:identity_search, {:ok, {:error, reason}}, socket)
handle_async(:identity_search, {:exit, reason}, socket)
```

Use LiveView streams for results:

```elixir
stream(socket, :results, results, reset: true)
```

Template parent:

```heex
<div id="identity-results" phx-update="stream">
  <div class="hidden only:block">No search results yet.</div>
  <article :for={{id, result} <- @streams.results} id={id}>...</article>
</div>
```

Result card content:

```text
source badge: IMDb via OMDb / TMDB / TVDB
poster thumbnail if present
title
year
media kind
overview
provider/source link
select button
```

Selecting a result:

```elixir
handle_event("select_result", %{"source" => source, "source-id" => source_id, "media-kind" => media_kind}, socket)
```

Behavior:

1. Fetch detail through `MediaIdentity.detail/4`, using cache.
2. Assign selected detail and show a confirmation/customization panel.
3. Do not persist immediately unless the UI is intentionally single-step. Prefer a confirmation step so the user can set content kind, season/episode/part/extra fields.

Confirmation panel fields:

```text
content_kind: movie/movie_part/episode/special/extra
season_number
episode_number
part_number
part_count
extra_kind
extra_title
```

Persist event:

```elixir
handle_event("lock_identity", %{"identity" => params}, socket)
```

Behavior:

1. Validate params with known source/media/content kinds.
2. Merge selected detail with user-entered Jellyfin fields.
3. Call `MediaIdentity.lock_target_identity/3`.
4. Refresh target assign from DB.
5. Show success flash.

Manual override:

Show a separate form with:

```text
source: imdb/tmdb/tvdb
source_id
media_kind
title optional
year optional
content_kind
season/episode/part/extra fields optional
```

Manual override should not call an external API unless the user clicks a separate “Verify” button.

Manual override validations:

```text
imdb IDs must look like tt1234567
tmdb IDs must be numeric
tvdb IDs must be numeric
title is optional but recommended
```

UI style:

Use the existing app style from `RipJobsLive` and `RipDetailLive`: rounded cards, `badge`, `button`, `input`, subtle gradients, and responsive stacked layouts.

No new core component is expected for the first pass.

## Error Handling

Provider missing API key: status `:not_configured`, not an error flash.

Provider timeout/failure: status `:error`, show a small provider status message, keep results from other providers.

Blank search: inline validation error.

Target missing/not scoped to user: navigate away with error flash.

Invalid manual ID: form validation error.

Invalid selected result payload: error flash and keep the page usable.

## Tests

### Context Tests

Add tests under:

```text
test/jack/media_identity_test.exs
test/jack/media_identity/providers/omdb_test.exs
test/jack/media_identity/providers/tmdb_test.exs
test/jack/media_identity/providers/tvdb_test.exs
```

Test search aggregation:

```text
returns combined results from configured providers
skips unconfigured providers
returns partial results when one provider errors
uses cache on repeated search
bypasses cache with refresh
does not call providers for blank queries
```

Test provider request mapping:

```text
OMDb maps any/movie/series/episode search to expected params
TMDB maps any/movie/series search to expected endpoints
TVDB maps auth/search/detail/episode-list to expected endpoints
```

Test normalization with static fixtures:

```text
test/support/fixtures/media_identity/omdb_search.json
test/support/fixtures/media_identity/omdb_detail_movie.json
test/support/fixtures/media_identity/tmdb_search_multi.json
test/support/fixtures/media_identity/tmdb_tv_detail.json
test/support/fixtures/media_identity/tvdb_search.json
test/support/fixtures/media_identity/tvdb_series_episodes.json
```

Fixtures can be captured once manually using real keys, sanitized if needed, and checked in. Tests must not make live API calls.

### Media Context Tests

Update `test/jack/media_test.exs`:

```text
lock_rip_identity/3 stores source/id/media_kind/metadata/locked_at
lock_rip_identity/3 broadcasts updated rip
lock_rip_identity/3 raises or rejects wrong user scope
lock_rip_identity/3 validates source IDs
```

Update `Jack.MediaFixtures.rip_fixture/2` only if needed.

### LiveView Tests

Add:

```text
test/jack_web/live/identity_live_test.exs
```

Use `Phoenix.LiveViewTest` and `LazyHTML` selectors.

Test cases:

```text
redirects unauthenticated user from /ripper/identify
renders target card for /ripper/identify?type=new_rip&id=<id>
defaults search field from rip title/disc/file data
submitting search streams provider results using Mox providers
provider status strip shows cached/fresh/error/not configured states
selecting a result shows confirmation panel
locking a selected result updates the rip
manual override updates the rip without provider calls
wrong user cannot identify another user's rip
```

Use key DOM IDs in tests, not raw HTML string matching.

## Implementation Order

1. Add migrations for rip identity fields, cache entries, and TVDB provider token cache.
2. Add schema fields and `Rip.identity_changeset/2`.
3. Add `Media.lock_rip_identity/3` and tests.
4. Add `Jack.MediaIdentity` structs, cache schema, provider behaviour, and provider config.
5. Add provider request builders and normalization functions with fixture tests.
6. Add provider HTTP calls using `Req`, runtime API keys, and TVDB token handling.
7. Add search aggregation, caching, refresh behavior, and Mox tests.
8. Add target resolver for `type=new_rip`.
9. Add `IdentityLive` route and LiveView UI.
10. Add LiveView tests.
11. Run `mix format` while iterating.
12. Run `mix precommit` before finishing.

## Acceptance Criteria

`/ripper/identify?type=new_rip&id=<rip_id>` renders for an authenticated user.

The page shows target rip information and any current locked identity.

The search form does not call APIs until submitted.

One search queries configured IMDb/OMDb, TMDB, and TVDB providers through the lookup context.

Results display source, title, year, media kind, external link, overview, and thumbnail/poster when available.

Provider failures do not fail the whole search.

Repeated searches use DB cache for 30 days.

The UI can refresh/bust cache for a search.

Selecting and confirming a result updates the rip identity fields.

Manual override can update source/id/media kind without making provider calls.

Tests use Mox or static fixtures and do not consume real API calls.

`mix precommit` passes.

## Notes For The Implementer

Do not use `String.to_atom/1` on user input.

Do not use `:httpc`, `HTTPoison`, or Tesla. Use `Req`.

Do not add a new GenServer for lookup state.

Do not store provider API keys in code, fixtures, tests, or the database.

Keep route additions inside the existing authenticated `live_session :require_authenticated_user` block.

Always pass `current_scope` into context functions.

Use `@current_scope.user`, never `@current_user`.

Use `<.input>` and `to_form/2` for forms.

Use LiveView streams for search results.

Use `mix precommit` before calling the work complete.
