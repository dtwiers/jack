defmodule Jack.MediaIdentity do
  @moduledoc """
  Context for resolving external media identities (IMDb, TMDB, TVDB).

  Provides search, detail, caching, and target resolution for identity locking.
  """

  import Ecto.Query, warn: false

  alias Jack.Accounts.Scope
  alias Jack.MediaIdentity.{CacheEntry, IdentityDetail, Search, SearchResult}
  alias Jack.Repo

  @ttl_days 30
  @default_providers [
    Jack.MediaIdentity.Providers.Omdb,
    Jack.MediaIdentity.Providers.Tmdb,
    Jack.MediaIdentity.Providers.Tvdb
  ]

  @doc """
  Searches across all configured providers.

  Returns `{:ok, %{results: [SearchResult.t()], provider_statuses: map()}}`.
  """
  def search(%Search{query: query}) when byte_size(query) < 1 do
    {:error, :blank_query}
  end

  def search(%Search{} = search) do
    provider_configs =
      providers()
      |> Enum.map(fn p -> %{module: p, source: p.source(), configured?: p.configured?()} end)

    search_ts = DateTime.utc_now(:second)
    cache_key_base = cache_key(search)

    provider_results =
      Task.async_stream(
        provider_configs,
        fn cfg ->
          cache_key = cache_key_for_provider(cache_key_base, cfg.source)

          {cfg.source,
           if cfg.configured? do
             run_provider_search(cfg.module, search, search_ts, cache_key, cfg.source)
           else
             %{results: [], status: :not_configured, message: nil}
           end}
        end,
        timeout: 10_000,
        ordered: false
      )
      |> Enum.map(fn
        {:ok, {source, result}} -> {source, result}
        {:exit, _reason} -> {:unknown, %{results: [], status: :error, message: "task exited"}}
      end)

    results = provider_results |> Enum.flat_map(fn {_, r} -> r.results end) |> sort_results()
    provider_statuses = build_provider_statuses(provider_configs, provider_results)

    {:ok, %{results: results, provider_statuses: provider_statuses}}
  end

  @doc """
  Fetches detail for a specific source_id from a provider.
  """
  def detail(source, source_id, media_kind, opts \\ []) do
    provider = provider_for_source(source)
    refresh? = Keyword.get(opts, :refresh?, false)
    search_ts = DateTime.utc_now(:second)
    cache_key = cache_key_for_detail(source, source_id, media_kind)

    case check_cache(cache_key, refresh?) do
      {:ok, :miss} ->
        case provider.detail(source_id, media_kind, opts) do
          {:ok, detail} ->
            store_cache(
              cache_key,
              source,
              :detail,
              %{},
              serialize_identity_detail(detail),
              search_ts
            )

            {:ok, detail}

          error ->
            error
        end

      {:ok, payload} ->
        {:ok, hydrate_identity_detail(payload)}
    end
  end

  @doc """
  Resolves a target record from route action and params.
  """
  def resolve_target(%Scope{} = scope, :ripper_identify, %{"type" => "new_rip", "id" => id}) do
    case Jack.Repo.get_by(Jack.Media.Rip, id: id, user_id: scope.user.id) do
      nil ->
        {:error, :unresolved_target}

      rip ->
        default_query =
          rip.title_name || rip.disc_name || Path.basename(rip.file_path || rip.output_path || "")

        subtitle = if rip.file_path, do: rip.file_path, else: rip.output_path
        current_identity = build_current_identity(rip)

        {:ok,
         %Jack.MediaIdentity.Target{
           type: :new_rip,
           id: rip.id,
           record: rip,
           title: rip.disc_name,
           subtitle: subtitle,
           default_query: default_query,
           current_identity: current_identity,
           return_path: "/rips/#{rip.id}"
         }}
    end
  end

  def resolve_target(_scope, _action, _params) do
    {:error, :unresolved_target}
  end

  @doc """
  Locks a target record's identity.

  Delegates to the appropriate persistence function based on target type.
  """
  def lock_target_identity(
        %Scope{} = scope,
        %Jack.MediaIdentity.Target{} = target,
        identity_attrs
      ) do
    case target.type do
      :new_rip ->
        Jack.Media.lock_rip_identity(scope, target.record, identity_attrs)

      _ ->
        {:error, :unsupported_target_type}
    end
  end

  defp providers do
    Application.get_env(:jack, :media_identity_providers, @default_providers)
  end

  defp provider_for_source(:imdb), do: Enum.find(providers(), &(&1.source() == :imdb))
  defp provider_for_source(:tmdb), do: Enum.find(providers(), &(&1.source() == :tmdb))
  defp provider_for_source(:tvdb), do: Enum.find(providers(), &(&1.source() == :tvdb))

  defp run_provider_search(provider, search, search_ts, cache_key, source) do
    search_cache_op = %{
      query: search.query,
      media_kind: search.media_kind,
      limit: search.limit
    }

    case check_cache(cache_key, search.refresh?) do
      {:ok, :miss} ->
        case provider.search(search) do
          {:ok, results} ->
            store_cache(
              cache_key,
              source,
              :search,
              search_cache_op,
              %{results: Enum.map(results, &serialize_search_result/1)},
              search_ts
            )

            %{results: results, status: :fresh, message: nil}

          {:error, reason} ->
            %{results: [], status: :error, message: inspect(reason)}
        end

      {:ok, payload} ->
        %{results: hydrate_search_results(payload), status: :cached, message: nil}
    end
  end

  defp hydrate_search_results(payload) do
    case cache_get(payload, :results) do
      results when is_list(results) -> Enum.map(results, &hydrate_search_result/1)
      _ -> []
    end
  end

  defp serialize_search_result(%SearchResult{} = result) do
    %{
      source: result.source,
      provider: result.provider,
      source_id: result.source_id,
      media_kind: result.media_kind,
      title: result.title,
      year: result.year,
      overview: result.overview,
      poster_url: result.poster_url,
      source_url: result.source_url,
      parent: result.parent,
      score: result.score,
      metadata: result.metadata
    }
    |> to_cache_value()
  end

  defp hydrate_search_result(%SearchResult{} = result), do: result

  defp hydrate_search_result(result) when is_map(result) do
    %SearchResult{
      source: parse_source(cache_get(result, :source)),
      provider: parse_provider(cache_get(result, :provider)),
      source_id: cache_get(result, :source_id),
      media_kind: parse_media_kind(cache_get(result, :media_kind)),
      title: cache_get(result, :title),
      year: cache_get(result, :year),
      overview: cache_get(result, :overview),
      poster_url: cache_get(result, :poster_url),
      source_url: cache_get(result, :source_url),
      parent: cache_get(result, :parent),
      score: cache_get(result, :score),
      metadata: cache_get(result, :metadata) || %{}
    }
  end

  defp serialize_identity_detail(%IdentityDetail{} = detail) do
    %{
      source: detail.source,
      provider: detail.provider,
      source_id: detail.source_id,
      media_kind: detail.media_kind,
      title: detail.title,
      year: detail.year,
      overview: detail.overview,
      poster_url: detail.poster_url,
      source_url: detail.source_url,
      jellyfin: detail.jellyfin,
      raw: detail.raw
    }
    |> to_cache_value()
  end

  defp hydrate_identity_detail(%IdentityDetail{} = detail), do: detail

  defp hydrate_identity_detail(detail) when is_map(detail) do
    %IdentityDetail{
      source: parse_source(cache_get(detail, :source)),
      provider: parse_provider(cache_get(detail, :provider)),
      source_id: cache_get(detail, :source_id),
      media_kind: parse_media_kind(cache_get(detail, :media_kind)),
      title: cache_get(detail, :title),
      year: cache_get(detail, :year),
      overview: cache_get(detail, :overview),
      poster_url: cache_get(detail, :poster_url),
      source_url: cache_get(detail, :source_url),
      jellyfin: cache_get(detail, :jellyfin) || %{},
      raw: cache_get(detail, :raw) || %{}
    }
  end

  defp to_cache_value(value) when is_map(value) do
    Map.new(value, fn {key, val} -> {cache_key_name(key), to_cache_value(val)} end)
  end

  defp to_cache_value(value) when is_list(value), do: Enum.map(value, &to_cache_value/1)
  defp to_cache_value(value) when is_boolean(value) or is_nil(value), do: value
  defp to_cache_value(value) when is_atom(value), do: Atom.to_string(value)
  defp to_cache_value(value), do: value

  defp cache_key_name(key) when is_atom(key), do: Atom.to_string(key)
  defp cache_key_name(key) when is_binary(key), do: key
  defp cache_key_name(key), do: to_string(key)

  defp cache_get(map, key) when is_map(map) and is_atom(key) do
    string_key = Atom.to_string(key)

    cond do
      Map.has_key?(map, key) -> Map.get(map, key)
      Map.has_key?(map, string_key) -> Map.get(map, string_key)
      true -> nil
    end
  end

  defp parse_source(:imdb), do: :imdb
  defp parse_source(:tmdb), do: :tmdb
  defp parse_source(:tvdb), do: :tvdb
  defp parse_source("imdb"), do: :imdb
  defp parse_source("tmdb"), do: :tmdb
  defp parse_source("tvdb"), do: :tvdb

  defp parse_provider(:omdb), do: :omdb
  defp parse_provider(:tmdb), do: :tmdb
  defp parse_provider(:tvdb), do: :tvdb
  defp parse_provider("omdb"), do: :omdb
  defp parse_provider("tmdb"), do: :tmdb
  defp parse_provider("tvdb"), do: :tvdb

  defp parse_media_kind(:movie), do: :movie
  defp parse_media_kind(:series), do: :series
  defp parse_media_kind(:episode), do: :episode
  defp parse_media_kind(:season), do: :season
  defp parse_media_kind(:special), do: :special
  defp parse_media_kind(:extra), do: :extra
  defp parse_media_kind("movie"), do: :movie
  defp parse_media_kind("series"), do: :series
  defp parse_media_kind("episode"), do: :episode
  defp parse_media_kind("season"), do: :season
  defp parse_media_kind("special"), do: :special
  defp parse_media_kind("extra"), do: :extra

  defp check_cache(_cache_key, true = _refresh?) do
    {:ok, :miss}
  end

  defp check_cache(cache_key, _refresh?) do
    now = DateTime.utc_now(:second)

    case Repo.get_by(CacheEntry, cache_key: cache_key) do
      nil ->
        {:ok, :miss}

      entry ->
        if DateTime.compare(entry.expires_at, now) == :gt do
          {:ok, entry.payload}
        else
          Repo.delete(entry)
          {:ok, :miss}
        end
    end
  end

  defp store_cache(cache_key, source, operation, request, payload, fetched_at) do
    now = DateTime.utc_now(:second)
    expires_at = DateTime.add(now, @ttl_days * 24 * 60 * 60, :second)

    attrs = %{
      cache_key: cache_key,
      source: Atom.to_string(source),
      operation: Atom.to_string(operation),
      request: to_cache_value(request),
      payload: to_cache_value(payload),
      fetched_at: fetched_at,
      expires_at: expires_at
    }

    %CacheEntry{}
    |> CacheEntry.changeset(attrs)
    |> Repo.insert(on_conflict: :replace_all, conflict_target: [:cache_key])
  end

  defp cache_key(search) do
    base = %{
      query: String.downcase(String.trim(search.query)),
      media_kind: search.media_kind,
      limit: search.limit
    }

    hash_content({:media_identity, :aggregate, base})
  end

  defp cache_key_for_provider(cache_key_base, source) do
    "#{cache_key_base}:#{source}"
  end

  defp cache_key_for_detail(source, source_id, media_kind) do
    hash_content({:media_identity, source, :detail, source_id, media_kind})
  end

  defp hash_content(term) do
    :crypto.hash(:sha256, :erlang.term_to_binary(term)) |> Base.encode16(case: :lower)
  end

  defp sort_results(results) do
    results
    |> Enum.sort_by(
      fn r -> {source_order(r.source), -(r.score || 0), r.year || 0, r.title} end,
      :asc
    )
  end

  defp source_order(:imdb), do: 0
  defp source_order(:tmdb), do: 1
  defp source_order(:tvdb), do: 2

  defp build_provider_statuses(provider_configs, provider_results) do
    result_map = Map.new(provider_results, fn {source, r} -> {source, r} end)

    provider_configs
    |> Enum.map(fn cfg ->
      {cfg.source,
       %{status: provider_status(cfg.configured?, result_map[cfg.source]), message: nil}}
    end)
    |> Map.new()
  end

  defp provider_status(true, nil), do: :error
  defp provider_status(true, %{status: s}), do: s
  defp provider_status(false, _), do: :not_configured

  defp build_current_identity(rip) do
    if rip.identity_source && rip.identity_source_id do
      %{
        source: rip.identity_source,
        source_id: rip.identity_source_id,
        media_kind: rip.identity_media_kind,
        metadata: rip.identity_metadata,
        locked_at: rip.identity_locked_at
      }
    end
  end
end
