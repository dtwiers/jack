defmodule Jack.Repo.Migrations.AddIdentityFieldsToRips do
  use Ecto.Migration

  def change do
    alter table(:rips) do
      add :identity_source, :string
      add :identity_source_id, :string
      add :identity_media_kind, :string
      add :identity_metadata, :map, null: false, default: %{}
      add :identity_locked_at, :utc_datetime
    end

    create index(:rips, [:user_id, :identity_source, :identity_source_id])
  end
end
