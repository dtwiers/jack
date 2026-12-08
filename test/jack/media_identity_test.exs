defmodule Jack.MediaIdentityTest do
  use Jack.DataCase, async: true

  import Mox
  import Jack.AccountsFixtures, only: [user_scope_fixture: 0]
  import Jack.MediaFixtures

  alias Jack.MediaIdentity
  alias Jack.MediaIdentity.CacheEntry
  alias Jack.MediaIdentity.IdentityDetail
  alias Jack.MediaIdentity.Search
  alias Jack.MediaIdentity.SearchResult

  setup :verify_on_exit!

  describe "search/1" do
    test "returns error for blank query" do
      assert {:error, :blank_query} = MediaIdentity.search(%Search{query: ""})
    end

    test "returns combined results from configured providers" do
      Jack.MediaIdentity.OmdbMock
      |> Mox.expect(:configured?, fn -> true end)
      |> Mox.expect(:source, fn -> :imdb end)
      |> Mox.expect(:search, fn _search ->
        {:ok,
         [
           %Jack.MediaIdentity.SearchResult{
             source: :imdb,
             provider: :omdb,
             source_id: "tt0133093",
             title: "The Matrix",
             media_kind: :movie,
             source_url: "https://imdb.com/title/tt0133093/"
           }
         ]}
      end)

      Jack.MediaIdentity.TmdbMock
      |> Mox.expect(:configured?, fn -> true end)
      |> Mox.expect(:source, fn -> :tmdb end)
      |> Mox.expect(:search, fn _search ->
        {:ok,
         [
           %Jack.MediaIdentity.SearchResult{
             source: :tmdb,
             provider: :tmdb,
             source_id: "603",
             title: "The Matrix",
             media_kind: :movie,
             source_url: "https://themoviedb.org/movie/603"
           }
         ]}
      end)

      Jack.MediaIdentity.TvdbMock
      |> Mox.expect(:configured?, fn -> true end)
      |> Mox.expect(:source, fn -> :tvdb end)
      |> Mox.expect(:search, fn _search ->
        {:ok,
         [
           %Jack.MediaIdentity.SearchResult{
             source: :tvdb,
             provider: :tvdb,
             source_id: "1234",
             title: "The Matrix",
             media_kind: :series,
             source_url: "https://thetvdb.com/series/the-matrix"
           }
         ]}
      end)

      assert {:ok, %{results: results, provider_statuses: statuses}} =
               MediaIdentity.search(%Search{query: "matrix", refresh?: true})

      assert length(results) == 3
      assert statuses[:imdb][:status] == :fresh
      assert statuses[:tmdb][:status] == :fresh
      assert statuses[:tvdb][:status] == :fresh
    end

    test "skips unconfigured providers" do
      Jack.MediaIdentity.OmdbMock
      |> Mox.expect(:configured?, fn -> false end)
      |> Mox.expect(:source, fn -> :imdb end)

      Jack.MediaIdentity.TmdbMock
      |> Mox.expect(:configured?, fn -> true end)
      |> Mox.expect(:source, fn -> :tmdb end)
      |> Mox.expect(:search, fn _search ->
        {:ok,
         [
           %Jack.MediaIdentity.SearchResult{
             source: :tmdb,
             provider: :tmdb,
             source_id: "603",
             title: "The Matrix",
             media_kind: :movie,
             source_url: "https://themoviedb.org/movie/603"
           }
         ]}
      end)

      Jack.MediaIdentity.TvdbMock
      |> Mox.expect(:configured?, fn -> false end)
      |> Mox.expect(:source, fn -> :tvdb end)

      assert {:ok, %{results: results, provider_statuses: statuses}} =
               MediaIdentity.search(%Search{query: "matrix", refresh?: true})

      assert length(results) == 1
      assert statuses[:imdb][:status] == :not_configured
      assert statuses[:tmdb][:status] == :fresh
      assert statuses[:tvdb][:status] == :not_configured
    end

    test "returns partial results when one provider errors" do
      Jack.MediaIdentity.OmdbMock
      |> Mox.expect(:configured?, fn -> true end)
      |> Mox.expect(:source, fn -> :imdb end)
      |> Mox.expect(:search, fn _search -> {:error, :api_error} end)

      Jack.MediaIdentity.TmdbMock
      |> Mox.expect(:configured?, fn -> true end)
      |> Mox.expect(:source, fn -> :tmdb end)
      |> Mox.expect(:search, fn _search ->
        {:ok,
         [
           %Jack.MediaIdentity.SearchResult{
             source: :tmdb,
             provider: :tmdb,
             source_id: "603",
             title: "The Matrix",
             media_kind: :movie,
             source_url: "https://themoviedb.org/movie/603"
           }
         ]}
      end)

      Jack.MediaIdentity.TvdbMock
      |> Mox.expect(:configured?, fn -> false end)
      |> Mox.expect(:source, fn -> :tvdb end)

      assert {:ok, %{results: results, provider_statuses: statuses}} =
               MediaIdentity.search(%Search{query: "matrix", refresh?: true})

      assert length(results) == 1
      assert statuses[:imdb][:status] == :error
      assert statuses[:tmdb][:status] == :fresh
      assert statuses[:tvdb][:status] == :not_configured
    end

    test "hydrates cached search results back into structs" do
      stub_provider_sources()

      Jack.MediaIdentity.OmdbMock
      |> Mox.stub(:configured?, fn -> false end)

      Jack.MediaIdentity.TmdbMock
      |> Mox.stub(:configured?, fn -> false end)

      Jack.MediaIdentity.TvdbMock
      |> Mox.stub(:configured?, fn -> true end)
      |> Mox.expect(:search, 1, fn _search ->
        {:ok,
         [
           %SearchResult{
             source: :tvdb,
             provider: :tvdb,
             source_id: "883",
             title: "Superman",
             media_kind: :movie,
             source_url: "https://thetvdb.com/search?id=883"
           }
         ]}
      end)

      assert {:ok, %{results: [%SearchResult{}]}} =
               MediaIdentity.search(%Search{query: "superman", refresh?: true})

      assert {:ok, %{results: [%SearchResult{} = cached]}} =
               MediaIdentity.search(%Search{query: "superman"})

      assert cached.source == :tvdb
      assert cached.source_id == "883"
    end
  end

  describe "detail/4" do
    test "stores detail cache as json-safe data" do
      stub_provider_sources()

      Jack.MediaIdentity.TvdbMock
      |> Mox.expect(:detail, 1, fn "883", :movie, _opts ->
        {:ok, tvdb_detail()}
      end)

      assert {:ok, %IdentityDetail{} = detail} =
               MediaIdentity.detail(:tvdb, "883", :movie, refresh?: true)

      assert detail.source == :tvdb
      assert detail.source_id == "883"

      assert %CacheEntry{payload: payload} =
               Repo.get_by(CacheEntry, source: "tvdb", operation: "detail")

      assert payload["source_id"] == "883"
      assert payload["source"] == "tvdb"
    end

    test "hydrates cached details back into structs" do
      stub_provider_sources()

      Jack.MediaIdentity.TvdbMock
      |> Mox.expect(:detail, 1, fn "883", :movie, _opts ->
        {:ok, tvdb_detail()}
      end)

      assert {:ok, %IdentityDetail{}} = MediaIdentity.detail(:tvdb, "883", :movie, refresh?: true)
      assert {:ok, %IdentityDetail{} = cached} = MediaIdentity.detail(:tvdb, "883", :movie)
      assert cached.source == :tvdb
      assert cached.provider == :tvdb
      assert cached.source_id == "883"
      assert cached.media_kind == :movie
    end
  end

  describe "resolve_target/3" do
    test "resolves new_rip target" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope)

      assert {:ok, target} =
               MediaIdentity.resolve_target(scope, :ripper_identify, %{
                 "type" => "new_rip",
                 "id" => to_string(rip.id)
               })

      assert target.type == :new_rip
      assert target.id == rip.id
      assert target.title == rip.title_name
      assert target.subtitle == "Disc: #{rip.disc_name} · Title index #{rip.title_index}"
    end

    test "returns error for unresolvable target" do
      scope = user_scope_fixture()

      assert {:error, :unresolved_target} =
               MediaIdentity.resolve_target(scope, :ripper_identify, %{"type" => "unknown"})
    end
  end

  describe "lock_target_identity/3" do
    test "locks identity for new_rip target" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope)

      assert {:ok, target} =
               MediaIdentity.resolve_target(scope, :ripper_identify, %{
                 "type" => "new_rip",
                 "id" => to_string(rip.id)
               })

      assert {:ok, updated} =
               MediaIdentity.lock_target_identity(scope, target, %{
                 source: :imdb,
                 source_id: "tt0133093",
                 media_kind: :movie,
                 metadata: %{title: "The Matrix"}
               })

      assert updated.identity_source == :imdb
      assert updated.identity_source_id == "tt0133093"
    end

    test "rejects path components and an explicit MKV suffix in desired filenames" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope)

      assert {:error, %Ecto.Changeset{}} =
               Jack.Media.set_desired_filename(scope, rip, "../outside")

      assert {:error, %Ecto.Changeset{}} =
               Jack.Media.set_desired_filename(scope, rip, "Movie.mkv")

      assert is_nil(Jack.Media.get_rip!(scope, rip.id).desired_filename)
    end
  end

  defp stub_provider_sources do
    Jack.MediaIdentity.OmdbMock |> Mox.stub(:source, fn -> :imdb end)
    Jack.MediaIdentity.TmdbMock |> Mox.stub(:source, fn -> :tmdb end)
    Jack.MediaIdentity.TvdbMock |> Mox.stub(:source, fn -> :tvdb end)
  end

  defp tvdb_detail do
    %IdentityDetail{
      source: :tvdb,
      provider: :tvdb,
      source_id: "883",
      media_kind: :movie,
      title: "Superman",
      year: 2025,
      overview: "A superhero movie.",
      source_url: "https://thetvdb.com/search?id=883",
      jellyfin: %{identifier_tag: "[tvdbid-883]", content_kind: :movie},
      raw: %{"id" => "883", "name" => "Superman"}
    }
  end
end
