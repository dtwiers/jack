defmodule Jack.MediaIdentity.SearchResult do
  @moduledoc false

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
