defmodule Jack.MediaIdentity.IdentityDetail do
  @moduledoc false

  use TypedStruct

  typedstruct enforce: true do
    field :source, atom()
    field :provider, atom()
    field :source_id, String.t()
    field :media_kind, atom()
    field :title, String.t()
    field :year, integer() | nil, default: nil
    field :overview, String.t() | nil, default: nil
    field :poster_url, String.t() | nil, default: nil
    field :source_url, String.t()
    field :jellyfin, map(), default: %{}
    field :raw, map(), default: %{}
  end
end
