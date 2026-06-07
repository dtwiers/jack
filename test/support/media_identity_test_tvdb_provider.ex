defmodule Jack.MediaIdentity.TestTvdbProvider do
  @moduledoc false

  @behaviour Jack.MediaIdentity.Provider

  alias Jack.MediaIdentity.IdentityDetail

  def source, do: :tvdb
  def provider, do: :tvdb
  def configured?, do: true
  def search(_search), do: {:ok, []}

  def detail("883", :movie, _opts) do
    {:ok,
     %IdentityDetail{
       source: :tvdb,
       provider: :tvdb,
       source_id: "883",
       media_kind: :movie,
       title: "Superman",
       source_url: "https://thetvdb.com/search?id=883",
       jellyfin: %{identifier_tag: "[tvdbid-883]", content_kind: :movie},
       raw: %{"id" => "883", "name" => "Superman"}
     }}
  end

  def detail(_source_id, _media_kind, _opts), do: {:error, :not_found}
  def episode_list(_series_id, _opts), do: {:ok, []}
end
