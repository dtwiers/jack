defmodule Jack.MediaIdentity.ProviderKey do
  @moduledoc false

  use Ecto.Schema
  import Ecto.Changeset

  @sources ~w(omdb tmdb tvdb)

  schema "media_identity_api_keys" do
    field :source, :string
    field :api_key, :string

    timestamps(type: :utc_datetime)
  end

  def changeset(provider_key, attrs) do
    provider_key
    |> cast(attrs, [:source, :api_key])
    |> update_change(:source, &String.trim/1)
    |> update_change(:api_key, &String.trim/1)
    |> validate_required([:source, :api_key])
    |> validate_inclusion(:source, @sources)
    |> unique_constraint(:source)
  end
end
