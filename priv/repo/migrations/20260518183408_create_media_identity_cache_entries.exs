defmodule Jack.Repo.Migrations.CreateMediaIdentityCacheEntries do
  use Ecto.Migration

  def change do
    create table(:media_identity_cache_entries) do
      add :cache_key, :string, null: false
      add :source, :string, null: false
      add :operation, :string, null: false
      add :request, :map, null: false
      add :payload, :map, null: false
      add :fetched_at, :utc_datetime, null: false
      add :expires_at, :utc_datetime, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:media_identity_cache_entries, [:cache_key])
    create index(:media_identity_cache_entries, [:source, :operation])
    create index(:media_identity_cache_entries, [:expires_at])
  end
end
