defmodule Jack.MediaIdentity.CacheEntry do
  use Ecto.Schema
  import Ecto.Changeset

  schema "media_identity_cache_entries" do
    field :cache_key, :string
    field :source, :string
    field :operation, :string
    field :request, :map
    field :payload, :map
    field :fetched_at, :utc_datetime
    field :expires_at, :utc_datetime

    timestamps(type: :utc_datetime)
  end

  def changeset(entry, attrs) do
    entry
    |> cast(attrs, [:cache_key, :source, :operation, :request, :payload, :fetched_at, :expires_at])
    |> validate_required([
      :cache_key,
      :source,
      :operation,
      :request,
      :payload,
      :fetched_at,
      :expires_at
    ])
  end
end
