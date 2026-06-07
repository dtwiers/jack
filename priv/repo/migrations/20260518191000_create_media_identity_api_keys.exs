defmodule Jack.Repo.Migrations.CreateMediaIdentityApiKeys do
  use Ecto.Migration

  def change do
    create table(:media_identity_api_keys) do
      add :source, :string, null: false
      add :api_key, :text, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:media_identity_api_keys, [:source])
  end
end
