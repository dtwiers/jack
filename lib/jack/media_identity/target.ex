defmodule Jack.MediaIdentity.Target do
  @moduledoc false

  use TypedStruct

  typedstruct enforce: true do
    field :type, atom()
    field :id, integer()
    field :record, struct()
    field :title, String.t()
    field :subtitle, String.t() | nil, default: nil
    field :default_query, String.t()
    field :current_identity, map() | nil, default: nil
    field :return_path, String.t()
  end
end
