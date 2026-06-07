defmodule Jack.MediaIdentity.Providers.Tvdb do
  @moduledoc false

  @behaviour Jack.MediaIdentity.Provider

  alias Jack.MediaIdentity.{IdentityDetail, ProviderKeys, RequestSpec, Search, SearchResult}

  @base_url "https://api4.thetvdb.com/v4"

  @impl true
  def source, do: :tvdb

  @impl true
  def provider, do: :tvdb

  @impl true
  def configured? do
    ProviderKeys.configured?(:tvdb)
  end

  @impl true
  def search(%Search{query: query, media_kind: media_kind, limit: limit}) do
    with {:ok, token} <- ensure_token() do
      spec = search_request(query, media_kind, limit, token)

      with {:ok, body} <- do_request(spec) do
        normalize_search_response(body)
      end
    end
  end

  @impl true
  def detail(source_id, media_kind, _opts) do
    with {:ok, token} <- ensure_token() do
      spec = detail_request(source_id, media_kind, token)

      with {:ok, body} <- do_request(spec) do
        normalize_detail_response(body, media_kind)
      end
    end
  end

  @impl true
  def episode_list(series_id, opts) do
    season_number = Keyword.get(opts, :season_number)

    with {:ok, token} <- ensure_token() do
      spec = episode_list_request(series_id, token, Keyword.take(opts, [:season_number]))

      with {:ok, body} <- do_request(spec) do
        normalize_episodes_response(body, series_id, season_number)
      end
    end
  end

  def search_request(query, media_kind, limit \\ 10, token) do
    params = %{query: query, limit: limit}

    params =
      case media_kind do
        :movie -> Map.put(params, :type, "movie")
        :series -> Map.put(params, :type, "series")
        _ -> params
      end

    %RequestSpec{
      method: :get,
      url: "#{@base_url}/search",
      headers: [{"Authorization", "Bearer #{token}"}],
      params: params
    }
  end

  def detail_request(source_id, :movie, token) do
    %RequestSpec{
      method: :get,
      url: "#{@base_url}/movies/#{source_id}/extended",
      headers: [{"Authorization", "Bearer #{token}"}]
    }
  end

  def detail_request(source_id, _media_kind, token) do
    %RequestSpec{
      method: :get,
      url: "#{@base_url}/series/#{source_id}/extended?meta=episodes",
      headers: [{"Authorization", "Bearer #{token}"}]
    }
  end

  def episode_list_request(series_id, token, opts) do
    params = %{page: 0}

    params =
      if season_number = opts[:season_number] do
        Map.put(params, :season, season_number)
      else
        params
      end

    %RequestSpec{
      method: :get,
      url: "#{@base_url}/series/#{series_id}/episodes/default",
      headers: [{"Authorization", "Bearer #{token}"}],
      params: params
    }
  end

  def login_request do
    %RequestSpec{
      method: :post,
      url: "#{@base_url}/login",
      json: %{apikey: api_key()}
    }
  end

  def normalize_search_response(body) do
    case body do
      %{"data" => results} when is_list(results) ->
        search_results =
          results
          |> Enum.map(&parse_search_item/1)
          |> Enum.filter(& &1)

        {:ok, search_results}

      _ ->
        {:ok, []}
    end
  end

  def normalize_detail_response(body, :movie) do
    case body do
      %{"data" => data} ->
        tvdb_id = parse_source_id(data["id"])
        title = data["name"] || data["title"] || ""

        {:ok,
         %IdentityDetail{
           source: :tvdb,
           provider: :tvdb,
           source_id: tvdb_id,
           media_kind: :movie,
           title: title,
           year: parse_year(data["firstAired"]),
           overview: data["overview"],
           poster_url: parse_poster(data),
           source_url: source_url(data),
           jellyfin: %{
             identifier_tag: "[tvdbid-#{tvdb_id}]",
             content_kind: :movie,
             title: title,
             year: parse_year(data["firstAired"])
           },
           raw: data
         }}

      _ ->
        {:error, :invalid_response}
    end
  end

  def normalize_detail_response(body, _media_kind) do
    case body do
      %{"data" => data} ->
        tvdb_id = parse_source_id(data["id"])
        title = data["name"] || ""

        {:ok,
         %IdentityDetail{
           source: :tvdb,
           provider: :tvdb,
           source_id: tvdb_id,
           media_kind: :series,
           title: title,
           year: parse_year(data["firstAired"]),
           overview: data["overview"],
           poster_url: parse_poster(data),
           source_url: source_url(data),
           jellyfin: %{
             identifier_tag: "[tvdbid-#{tvdb_id}]",
             content_kind: :episode,
             title: title,
             year: parse_year(data["firstAired"]),
             series_title: title,
             series_year: parse_year(data["firstAired"])
           },
           raw: data
         }}

      _ ->
        {:error, :invalid_response}
    end
  end

  def normalize_episodes_response(body, series_id, season_number) do
    case body do
      %{"data" => %{"episodes" => episodes}} when is_list(episodes) ->
        result =
          episodes
          |> Enum.map(fn ep ->
            ep_id = parse_source_id(ep["id"])
            ep_title = ep["name"] || ""

            episode_season = ep["seasonNumber"] || season_number

            %IdentityDetail{
              source: :tvdb,
              provider: :tvdb,
              source_id: ep_id,
              media_kind: :episode,
              title: ep_title,
              year: parse_year(ep["firstAired"]),
              overview: ep["overview"],
              poster_url: parse_poster(ep),
              source_url: source_url(ep),
              jellyfin: %{
                series_id: series_id,
                season_number: episode_season,
                episode_number: ep["number"]
              }
            }
          end)

        {:ok, result}

      _ ->
        {:ok, []}
    end
  end

  defp parse_search_item(item) do
    source_id = parse_source_id(item["tvdb_id"] || item["id"])
    title = item["name"] || item["title"] || ""

    if source_id && title != "" do
      media_type = item["type"] || "series"

      %SearchResult{
        source: :tvdb,
        provider: :tvdb,
        source_id: source_id,
        media_kind: parse_media_kind(media_type),
        title: title,
        year: parse_year(item["year"] || item["firstAired"]),
        overview: item["overview"],
        poster_url: parse_poster(item),
        source_url: source_url(item),
        score: item["score"],
        metadata: %{raw: item}
      }
    end
  end

  defp parse_media_kind("movie"), do: :movie
  defp parse_media_kind("series"), do: :series
  defp parse_media_kind(_), do: :series

  defp parse_year(nil), do: nil

  defp parse_year(value) when is_integer(value), do: value

  defp parse_year(value) when is_binary(value) do
    case String.split(value, "-") do
      [year | _] ->
        case Integer.parse(year) do
          {y, _} -> y
          :error -> nil
        end

      _ ->
        nil
    end
  end

  defp parse_poster(%{"image" => image}) when is_binary(image) and image != "", do: image
  defp parse_poster(%{"thumbnail" => thumb}) when is_binary(thumb) and thumb != "", do: thumb
  defp parse_poster(%{"poster" => poster}) when is_binary(poster) and poster != "", do: poster
  defp parse_poster(_), do: nil

  defp source_url(%{"url" => url}) when is_binary(url) and url != "", do: url

  defp source_url(%{"slug" => slug}) when is_binary(slug) and slug != "" do
    "https://thetvdb.com/series/#{slug}"
  end

  defp source_url(%{"tvdb_id" => id}) when is_integer(id) or is_binary(id),
    do: "https://thetvdb.com/search?id=#{parse_source_id(id)}"

  defp source_url(%{"id" => id}) when is_integer(id) or is_binary(id),
    do: "https://thetvdb.com/search?id=#{parse_source_id(id)}"

  defp source_url(_), do: "https://thetvdb.com/search"

  defp parse_source_id(nil), do: nil
  defp parse_source_id(id) when is_integer(id), do: Integer.to_string(id)
  defp parse_source_id(id) when is_binary(id), do: id

  defp api_key, do: ProviderKeys.api_key(:tvdb)

  defp ensure_token do
    spec = login_request()

    case do_request(spec) do
      {:ok, %{"data" => %{"token" => token}}} ->
        {:ok, token}

      {:error, reason} ->
        {:error, reason}

      _ ->
        {:error, :invalid_response}
    end
  end

  defp do_request(%RequestSpec{method: :post, url: url, json: json}) do
    req = Req.new(base_url: url, json: json)

    case Req.post(req) do
      {:ok, %{status: 200, body: body}} -> {:ok, body}
      {:ok, %{status: status}} -> {:error, {:http_error, status}}
      {:error, reason} -> {:error, reason}
    end
  end

  defp do_request(%RequestSpec{method: :get, url: url, headers: headers, params: params}) do
    req = Req.new(base_url: url, headers: Map.new(headers), params: params)

    case Req.get(req) do
      {:ok, %{status: 200, body: body}} -> {:ok, body}
      {:ok, %{status: status}} -> {:error, {:http_error, status}}
      {:error, reason} -> {:error, reason}
    end
  end
end
