defmodule Jack.MediaIdentity.Providers.Omdb do
  @moduledoc false

  @behaviour Jack.MediaIdentity.Provider

  alias Jack.MediaIdentity.{IdentityDetail, ProviderKeys, RequestSpec, Search, SearchResult}

  @base_url "https://www.omdbapi.com/"
  @imdb_url "https://www.imdb.com/title/"

  @impl true
  def source, do: :imdb

  @impl true
  def provider, do: :omdb

  @impl true
  def configured? do
    ProviderKeys.configured?(:omdb)
  end

  @impl true
  def search(%Search{query: query, media_kind: media_kind, limit: _limit}) do
    spec = search_request(query, media_kind)

    with {:ok, body} <- do_request(spec) do
      normalize_search_response(body)
    end
  end

  @impl true
  def detail(source_id, _media_kind, _opts) do
    spec = detail_request(source_id)

    with {:ok, body} <- do_request(spec) do
      normalize_detail_response(body)
    end
  end

  @impl true
  def episode_list(series_id, opts) do
    season_number = Keyword.get(opts, :season_number, 1)

    spec = episode_list_request(series_id, season_number)

    with {:ok, body} <- do_request(spec) do
      normalize_episode_list_response(body, series_id)
    end
  end

  def search_request(query, media_kind) do
    params = %{s: query, page: 1}

    params =
      case media_kind do
        :movie -> Map.put(params, :type, "movie")
        :series -> Map.put(params, :type, "series")
        :episode -> Map.put(params, :type, "episode")
        :any -> params
      end

    %RequestSpec{
      method: :get,
      url: @base_url,
      params: add_key(params)
    }
  end

  def detail_request(source_id) do
    %RequestSpec{
      method: :get,
      url: @base_url,
      params: add_key(%{i: source_id, plot: "full"})
    }
  end

  def episode_list_request(series_id, season_number) do
    %RequestSpec{
      method: :get,
      url: @base_url,
      params: add_key(%{i: series_id, Season: season_number})
    }
  end

  def normalize_search_response(body) do
    case body do
      %{"Search" => results} when is_list(results) ->
        search_results =
          results
          |> Enum.map(&parse_search_item/1)
          |> Enum.filter(& &1)

        {:ok, search_results}

      %{"Error" => _error} ->
        {:ok, []}

      _ ->
        {:ok, []}
    end
  end

  def normalize_detail_response(body) do
    case body do
      %{"imdbID" => imdb_id, "Title" => title} ->
        {:ok, parse_detail_item(body, imdb_id, title)}

      %{"Error" => error} ->
        {:error, error}

      _ ->
        {:error, :invalid_response}
    end
  end

  def normalize_episode_list_response(body, series_id) do
    case body do
      %{"Episodes" => episodes, "Season" => season} when is_list(episodes) ->
        season_num = String.to_integer(season)

        result =
          episodes
          |> Enum.map(fn ep ->
            ep_imdb_id = ep["imdbID"]

            %IdentityDetail{
              source: :imdb,
              provider: :omdb,
              source_id: ep_imdb_id,
              media_kind: :episode,
              title: ep["Title"] || "",
              year: parse_year(ep["Released"]),
              source_url: source_url(ep_imdb_id),
              jellyfin: %{
                series_id: series_id,
                season_number: season_num,
                episode_number: parse_episode_number(ep["Episode"])
              }
            }
          end)

        {:ok, result}

      %{"Error" => error} ->
        {:error, error}

      _ ->
        {:ok, []}
    end
  end

  defp parse_search_item(item) do
    imdb_id = item["imdbID"]
    title = item["Title"]

    if imdb_id && title do
      %SearchResult{
        source: :imdb,
        provider: :omdb,
        source_id: imdb_id,
        media_kind: parse_media_kind(item["Type"]),
        title: title,
        year: parse_year(item["Year"]),
        overview: item["Plot"],
        poster_url: parse_poster(item["Poster"]),
        source_url: source_url(imdb_id),
        metadata: %{raw: item}
      }
    end
  end

  defp parse_detail_item(body, imdb_id, title) do
    %IdentityDetail{
      source: :imdb,
      provider: :omdb,
      source_id: imdb_id,
      media_kind: parse_media_kind(body["Type"]),
      title: title,
      year: parse_year(body["Year"]),
      overview: body["Plot"],
      poster_url: parse_poster(body["Poster"]),
      source_url: source_url(imdb_id),
      jellyfin: %{
        identifier_tag: "[imdbid-#{imdb_id}]",
        content_kind: parse_content_kind(body["Type"]),
        title: title,
        year: parse_year(body["Year"]),
        series_title: (body["Type"] == "series" && title) || nil,
        series_year: (body["Type"] == "series" && parse_year(body["Year"])) || nil
      },
      raw: body
    }
  end

  defp parse_media_kind("movie"), do: :movie
  defp parse_media_kind("series"), do: :series
  defp parse_media_kind("episode"), do: :episode
  defp parse_media_kind(_), do: :movie

  defp parse_content_kind("movie"), do: :movie
  defp parse_content_kind("series"), do: :episode
  defp parse_content_kind("episode"), do: :episode
  defp parse_content_kind(_), do: :movie

  defp parse_year(year) when is_binary(year) do
    case Integer.parse(year) do
      {y, _} ->
        y

      :error ->
        case Regex.run(~r/^(\d{4})/, year) do
          [_, y] -> String.to_integer(y)
          nil -> nil
        end
    end
  end

  defp parse_year(_), do: nil

  defp parse_poster("N/A"), do: nil
  defp parse_poster(url) when is_binary(url) and url != "", do: url
  defp parse_poster(_), do: nil

  defp parse_episode_number(nil), do: nil

  defp parse_episode_number(ep) when is_binary(ep) do
    case Integer.parse(ep) do
      {n, _} -> n
      :error -> nil
    end
  end

  defp source_url(imdb_id), do: "#{@imdb_url}#{imdb_id}/"

  defp api_key, do: ProviderKeys.api_key(:omdb)

  defp add_key(params), do: Map.put(params, :apikey, api_key())

  defp do_request(%RequestSpec{method: :get, url: url, params: params}) do
    req = Req.new(base_url: url, params: params)

    case Req.get(req) do
      {:ok, %{status: 200, body: body}} -> {:ok, body}
      {:ok, %{status: status}} -> {:error, {:http_error, status}}
      {:error, reason} -> {:error, reason}
    end
  end
end
