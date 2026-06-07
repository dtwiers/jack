defmodule Jack.MediaIdentity.Provider do
  @moduledoc false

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
