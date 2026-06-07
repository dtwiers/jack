defmodule Jack.MediaIdentity.Providers.Tmdb do
  @moduledoc false

  @behaviour Jack.MediaIdentity.Provider

  alias Jack.MediaIdentity.{IdentityDetail, ProviderKeys, RequestSpec, Search, SearchResult}

  @base_url "https://api.themoviedb.org/3"
  @image_url "https://image.tmdb.org/t/p/w342"
  @movie_url "https://www.themoviedb.org/movie/"
  @tv_url "https://www.themoviedb.org/tv/"

  @impl true
  def source, do: :tmdb

  @impl true
  def provider, do: :tmdb

  @impl true
  def configured? do
    ProviderKeys.configured?(:tmdb)
  end

  @impl true
  def search(%Search{query: query, media_kind: media_kind, limit: limit}) do
    spec = search_request(query, media_kind, limit)

    with {:ok, body} <- do_request(spec) do
      normalize_search_response(body)
    end
  end

  @impl true
  def detail(source_id, media_kind, _opts) do
    spec = detail_request(source_id, media_kind)

    with {:ok, body} <- do_request(spec) do
      normalize_detail_response(body, media_kind)
    end
  end

  @impl true
  def episode_list(series_id, opts) do
    season_number = Keyword.get(opts, :season_number, 1)

    spec = season_detail_request(series_id, season_number)

    with {:ok, body} <- do_request(spec) do
      normalize_season_response(body, series_id, season_number)
    end
  end

  def search_request(query, media_kind, _limit \\ 10) do
    endpoint =
      case media_kind do
        :movie -> "/search/movie"
        :series -> "/search/tv"
        _ -> "/search/multi"
      end

    %RequestSpec{
      method: :get,
      url: "#{@base_url}#{endpoint}",
      params: add_key(%{query: query, include_adult: false, page: 1})
    }
  end

  def detail_request(source_id, :movie) do
    %RequestSpec{
      method: :get,
      url: "#{@base_url}/movie/#{source_id}",
      params: add_key(%{})
    }
  end

  def detail_request(source_id, _media_kind) do
    %RequestSpec{
      method: :get,
      url: "#{@base_url}/tv/#{source_id}",
      params: add_key(%{})
    }
  end

  def season_detail_request(series_id, season_number) do
    %RequestSpec{
      method: :get,
      url: "#{@base_url}/tv/#{series_id}/season/#{season_number}",
      params: add_key(%{})
    }
  end

  def normalize_search_response(body) do
    case body do
      %{"results" => results} when is_list(results) ->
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
      %{"id" => id} ->
        tmdb_id = Integer.to_string(id)
        title = body["title"] || body["original_title"] || ""

        {:ok,
         %IdentityDetail{
           source: :tmdb,
           provider: :tmdb,
           source_id: tmdb_id,
           media_kind: :movie,
           title: title,
           year: parse_year(body["release_date"]),
           overview: body["overview"],
           poster_url: parse_poster(body["poster_path"]),
           source_url: "#{@movie_url}#{tmdb_id}",
           jellyfin: %{
             identifier_tag: "[tmdbid-#{tmdb_id}]",
             content_kind: :movie,
             title: title,
             year: parse_year(body["release_date"])
           },
           raw: body
         }}

      _ ->
        {:error, :invalid_response}
    end
  end

  def normalize_detail_response(body, media_kind) do
    case body do
      %{"id" => id} ->
        tmdb_id = Integer.to_string(id)
        title = body["name"] || body["original_name"] || ""

        {:ok,
         %IdentityDetail{
           source: :tmdb,
           provider: :tmdb,
           source_id: tmdb_id,
           media_kind: media_kind,
           title: title,
           year: parse_year(body["first_air_date"]),
           overview: body["overview"],
           poster_url: parse_poster(body["poster_path"]),
           source_url: "#{@tv_url}#{tmdb_id}",
           jellyfin: %{
             identifier_tag: "[tmdbid-#{tmdb_id}]",
             content_kind: if(media_kind == :series, do: :episode, else: media_kind),
             title: title,
             year: parse_year(body["first_air_date"]),
             series_title: title,
             series_year: parse_year(body["first_air_date"])
           },
           raw: body
         }}

      _ ->
        {:error, :invalid_response}
    end
  end

  def normalize_season_response(body, series_id, season_number) do
    case body do
      %{"episodes" => episodes} when is_list(episodes) ->
        result =
          episodes
          |> Enum.map(fn ep ->
            ep_id = Integer.to_string(ep["id"])

            %IdentityDetail{
              source: :tmdb,
              provider: :tmdb,
              source_id: ep_id,
              media_kind: :episode,
              title: ep["name"] || "",
              year: parse_year(ep["air_date"]),
              overview: ep["overview"],
              poster_url: parse_poster(ep["still_path"]),
              source_url:
                "#{@tv_url}#{series_id}/season/#{season_number}/episode/#{ep["episode_number"]}",
              jellyfin: %{
                series_id: series_id,
                season_number: season_number,
                episode_number: ep["episode_number"]
              }
            }
          end)

        {:ok, result}

      _ ->
        {:ok, []}
    end
  end

  defp parse_search_item(item) do
    id = item["id"]
    media_type = item["media_type"] || infer_media_type(item)

    source_id = id && Integer.to_string(id)
    title = item["title"] || item["name"] || ""

    if source_id && title != "" do
      media_kind = parse_media_kind(media_type)

      %SearchResult{
        source: :tmdb,
        provider: :tmdb,
        source_id: source_id,
        media_kind: media_kind,
        title: title,
        year: parse_year(item["release_date"] || item["first_air_date"]),
        overview: item["overview"],
        poster_url: parse_poster(item["poster_path"]),
        source_url:
          if media_kind == :movie do
            "#{@movie_url}#{source_id}"
          else
            "#{@tv_url}#{source_id}"
          end,
        score: item["vote_average"],
        metadata: %{raw: item}
      }
    end
  end

  defp infer_media_type(%{"title" => _}), do: "movie"
  defp infer_media_type(%{"name" => _}), do: "tv"
  defp infer_media_type(_), do: "movie"

  defp parse_media_kind("movie"), do: :movie
  defp parse_media_kind("tv"), do: :series
  defp parse_media_kind(_), do: :movie

  defp parse_year(nil), do: nil

  defp parse_year(date) when is_binary(date) do
    case String.split(date, "-") do
      [year | _] ->
        case Integer.parse(year) do
          {y, _} -> y
          :error -> nil
        end

      _ ->
        nil
    end
  end

  defp parse_poster(nil), do: nil
  defp parse_poster(path) when is_binary(path) and path != "", do: "#{@image_url}#{path}"
  defp parse_poster(_), do: nil

  defp api_key, do: ProviderKeys.api_key(:tmdb)

  defp add_key(params), do: Map.put(params, :api_key, api_key())

  defp do_request(%RequestSpec{method: :get, url: url, params: params}) do
    req = Req.new(base_url: url, params: params)

    case Req.get(req) do
      {:ok, %{status: 200, body: body}} -> {:ok, body}
      {:ok, %{status: status}} -> {:error, {:http_error, status}}
      {:error, reason} -> {:error, reason}
    end
  end
end
