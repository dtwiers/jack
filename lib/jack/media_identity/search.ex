defmodule Jack.MediaIdentity.Search do
  @moduledoc false

  use TypedStruct

  @type media_kind :: :any | :movie | :series | :episode

  typedstruct enforce: true do
    field :query, String.t()
    field :media_kind, media_kind(), default: :any
    field :limit, pos_integer(), default: 10
    field :refresh?, boolean(), default: false
  end
end
