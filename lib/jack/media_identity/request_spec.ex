defmodule Jack.MediaIdentity.RequestSpec do
  @moduledoc false

  use TypedStruct

  typedstruct enforce: true do
    field :method, :get | :post
    field :url, String.t()
    field :headers, [{String.t(), String.t()}], default: []
    field :params, map(), default: %{}
    field :json, map() | nil, default: nil
  end
end
