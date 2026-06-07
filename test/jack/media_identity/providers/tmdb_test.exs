defmodule Jack.MediaIdentity.Providers.TmdbTest do
  use Jack.DataCase, async: true

  alias Jack.MediaIdentity.ProviderKeys
  alias Jack.MediaIdentity.Providers.Tmdb

  describe "search_request/2" do
    test "maps multi search for any media kind" do
      ProviderKeys.put_api_key(:tmdb, "tmdb-db-key")

      spec = Tmdb.search_request("matrix", :any)
      assert spec.url =~ "/search/multi"
      assert spec.params[:query] == "matrix"
      assert spec.params[:api_key] == "tmdb-db-key"
    end

    test "maps movie search to /search/movie" do
      spec = Tmdb.search_request("matrix", :movie)
      assert spec.url =~ "/search/movie"
    end

    test "maps series search to /search/tv" do
      spec = Tmdb.search_request("matrix", :series)
      assert spec.url =~ "/search/tv"
    end
  end

  describe "detail_request/2" do
    test "builds movie detail request" do
      spec = Tmdb.detail_request("603", :movie)
      assert spec.url =~ "/movie/603"
    end

    test "builds series detail request" do
      spec = Tmdb.detail_request("1396", :series)
      assert spec.url =~ "/tv/1396"
    end
  end

  describe "normalize_search_response/1" do
    test "parses multi search results" do
      body =
        File.read!("test/support/fixtures/media_identity/tmdb_search_multi.json")
        |> Jason.decode!()

      assert {:ok, results} = Tmdb.normalize_search_response(body)
      assert length(results) == 2

      movie = Enum.find(results, &(&1.media_kind == :movie))
      assert movie.source == :tmdb
      assert movie.source_id == "603"
      assert movie.title == "The Matrix"
      assert movie.year == 1999

      series = Enum.find(results, &(&1.media_kind == :series))
      assert series.source == :tmdb
      assert series.source_id == "1396"
      assert series.title == "The Matrix: Path of Neo"
    end

    test "returns empty list for no results" do
      body = %{"results" => [], "page" => 1, "total_pages" => 0, "total_results" => 0}
      assert {:ok, []} = Tmdb.normalize_search_response(body)
    end
  end

  describe "normalize_detail_response/2" do
    test "parses movie detail" do
      body =
        File.read!("test/support/fixtures/media_identity/tmdb_tv_detail.json") |> Jason.decode!()

      assert {:ok, detail} = Tmdb.normalize_detail_response(body, :series)
      assert detail.source == :tmdb
      assert detail.source_id == "1396"
      assert detail.title == "The Matrix"
      assert detail.media_kind == :series
      assert detail.jellyfin[:identifier_tag] == "[tmdbid-1396]"
    end
  end

  describe "normalize_season_response/3" do
    test "parses season episodes" do
      body = %{
        "id" => 1396,
        "season_number" => 1,
        "episodes" => [
          %{
            "id" => 1001,
            "name" => "Pilot",
            "episode_number" => 1,
            "air_date" => "1999-03-31",
            "overview" => "",
            "still_path" => nil
          },
          %{
            "id" => 1002,
            "name" => "The Descent",
            "episode_number" => 2,
            "air_date" => "1999-04-07",
            "overview" => "",
            "still_path" => nil
          }
        ]
      }

      assert {:ok, episodes} = Tmdb.normalize_season_response(body, "1396", 1)
      assert length(episodes) == 2
      assert List.first(episodes).media_kind == :episode
      assert List.first(episodes).jellyfin[:season_number] == 1
      assert List.first(episodes).jellyfin[:episode_number] == 1
    end
  end
end
