defmodule Jack.MediaIdentity.Providers.OmdbTest do
  use Jack.DataCase, async: true

  alias Jack.MediaIdentity.ProviderKeys
  alias Jack.MediaIdentity.Providers.Omdb

  describe "search_request/2" do
    test "maps any media kind search to expected params" do
      ProviderKeys.put_api_key(:omdb, "omdb-db-key")

      spec = Omdb.search_request("matrix", :any)
      assert spec.method == :get
      assert spec.url == "https://www.omdbapi.com/"
      assert spec.params[:s] == "matrix"
      assert spec.params[:page] == 1
      assert spec.params[:apikey] == "omdb-db-key"
      refute Map.has_key?(spec.params, :type)
    end

    test "adds type=movie for movie search" do
      spec = Omdb.search_request("matrix", :movie)
      assert spec.params[:type] == "movie"
    end

    test "adds type=series for series search" do
      spec = Omdb.search_request("matrix", :series)
      assert spec.params[:type] == "series"
    end

    test "adds type=episode for episode search" do
      spec = Omdb.search_request("matrix", :episode)
      assert spec.params[:type] == "episode"
    end
  end

  describe "detail_request/1" do
    test "builds detail request with imdb id" do
      spec = Omdb.detail_request("tt0133093")
      assert spec.params[:i] == "tt0133093"
      assert spec.params[:plot] == "full"
    end
  end

  describe "normalize_search_response/1" do
    test "parses search results from valid response" do
      body =
        File.read!("test/support/fixtures/media_identity/omdb_search.json") |> Jason.decode!()

      assert {:ok, results} = Omdb.normalize_search_response(body)
      assert length(results) == 3

      first = List.first(results)
      assert first.source == :imdb
      assert first.provider == :omdb
      assert first.source_id == "tt0133093"
      assert first.title == "The Matrix"
      assert first.year == 1999
      assert first.media_kind == :movie
    end

    test "returns empty list for error response" do
      body = %{"Error" => "Movie not found!", "Response" => "False"}
      assert {:ok, []} = Omdb.normalize_search_response(body)
    end
  end

  describe "normalize_detail_response/1" do
    test "parses movie detail from valid response" do
      body =
        File.read!("test/support/fixtures/media_identity/omdb_detail_movie.json")
        |> Jason.decode!()

      assert {:ok, detail} = Omdb.normalize_detail_response(body)
      assert detail.source == :imdb
      assert detail.provider == :omdb
      assert detail.source_id == "tt0133093"
      assert detail.title == "The Matrix"
      assert detail.year == 1999
      assert detail.media_kind == :movie
      assert detail.jellyfin[:identifier_tag] == "[imdbid-tt0133093]"
      assert detail.jellyfin[:content_kind] == :movie
    end
  end

  describe "normalize_episode_list_response/2" do
    test "parses season episodes" do
      body = %{
        "Episodes" => [
          %{
            "Title" => "Episode 1",
            "imdbID" => "tt1234567",
            "Episode" => "1",
            "Released" => "1999-03-31"
          },
          %{
            "Title" => "Episode 2",
            "imdbID" => "tt7654321",
            "Episode" => "2",
            "Released" => "1999-04-07"
          }
        ],
        "Season" => "1",
        "Response" => "True"
      }

      assert {:ok, episodes} = Omdb.normalize_episode_list_response(body, "tt0133093")
      assert length(episodes) == 2
      assert List.first(episodes).media_kind == :episode
      assert List.first(episodes).jellyfin[:season_number] == 1
      assert List.first(episodes).jellyfin[:episode_number] == 1
    end
  end
end
