defmodule Jack.Repo.Migrations.DropMediaIdentityProviderTokens do
  use Ecto.Migration

  def change do
    drop_if_exists table(:media_identity_provider_tokens)
  end
end
