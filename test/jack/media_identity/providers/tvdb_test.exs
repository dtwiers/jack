defmodule Jack.MediaIdentity.Providers.TvdbTest do
  use Jack.DataCase, async: true

  alias Jack.MediaIdentity.ProviderKeys
  alias Jack.MediaIdentity.Providers.Tvdb

  describe "search_request/4" do
    test "builds search request with query and token" do
      spec = Tvdb.search_request("matrix", :any, 10, "test-token")
      assert spec.url =~ "/search"
      assert spec.params[:query] == "matrix"
      assert spec.params[:limit] == 10
      assert spec.headers == [{"Authorization", "Bearer test-token"}]
    end

    test "adds type=movie for movie search" do
      spec = Tvdb.search_request("matrix", :movie, 10, "token")
      assert spec.params[:type] == "movie"
    end

    test "adds type=series for series search" do
      spec = Tvdb.search_request("matrix", :series, 10, "token")
      assert spec.params[:type] == "series"
    end
  end

  describe "login_request/0" do
    test "builds login request with api key" do
      ProviderKeys.put_api_key(:tvdb, "tvdb-db-key")

      spec = Tvdb.login_request()
      assert spec.method == :post
      assert spec.url =~ "/login"
      assert spec.json[:apikey] == "tvdb-db-key"
    end
  end

  describe "normalize_search_response/1" do
    test "parses search results" do
      body =
        File.read!("test/support/fixtures/media_identity/tvdb_search.json") |> Jason.decode!()

      assert {:ok, results} = Tvdb.normalize_search_response(body)
      assert length(results) == 2

      series = Enum.find(results, &(&1.media_kind == :series))
      assert series.source == :tvdb
      assert series.source_id == "1234"
      assert series.title == "The Matrix"
      assert series.year == 1999

      movie = Enum.find(results, &(&1.media_kind == :movie))
      assert movie.source == :tvdb
      assert movie.source_id == "5678"
    end

    test "returns empty list for empty response" do
      body = %{"data" => []}
      assert {:ok, []} = Tvdb.normalize_search_response(body)
    end
  end

  describe "normalize_detail_response/2" do
    test "parses series detail" do
      body = %{
        "data" => %{
          "id" => 1234,
          "name" => "The Matrix",
          "firstAired" => "1999-03-31",
          "overview" => "A computer hacker learns about the true nature of reality.",
          "image" => "https://artworks.thetvdb.com/banners/posters/1234.jpg",
          "slug" => "the-matrix"
        }
      }

      assert {:ok, detail} = Tvdb.normalize_detail_response(body, :series)
      assert detail.source == :tvdb
      assert detail.source_id == "1234"
      assert detail.title == "The Matrix"
      assert detail.year == 1999
      assert detail.jellyfin[:identifier_tag] == "[tvdbid-1234]"
    end

    test "parses movie detail" do
      body = %{
        "data" => %{
          "id" => 5678,
          "name" => "The Matrix Reloaded",
          "firstAired" => "2003-05-15",
          "overview" => "Neo and the rebel leaders estimate that they have 72 hours.",
          "image" => "https://artworks.thetvdb.com/banners/posters/5678.jpg",
          "slug" => "the-matrix-reloaded"
        }
      }

      assert {:ok, detail} = Tvdb.normalize_detail_response(body, :movie)
      assert detail.source == :tvdb
      assert detail.source_id == "5678"
      assert detail.title == "The Matrix Reloaded"
      assert detail.media_kind == :movie
    end
  end

  describe "normalize_episodes_response/3" do
    test "parses series episodes" do
      body =
        File.read!("test/support/fixtures/media_identity/tvdb_series_episodes.json")
        |> Jason.decode!()

      assert {:ok, episodes} = Tvdb.normalize_episodes_response(body, "1234", 1)
      assert length(episodes) == 2
      assert List.first(episodes).media_kind == :episode
      assert List.first(episodes).jellyfin[:season_number] == 1
      assert List.first(episodes).jellyfin[:episode_number] == 1
    end
  end
end
