defmodule Jack.Repo.Migrations.CreateMediaIdentityProviderTokens do
  use Ecto.Migration

  def change do
    create table(:media_identity_provider_tokens) do
      add :source, :string, null: false
      add :token, :text, null: false
      add :expires_at, :utc_datetime, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:media_identity_provider_tokens, [:source])
  end
end
