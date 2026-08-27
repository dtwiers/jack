defmodule Jack.Repo.Migrations.AddSkipDiscValidationToRips do
  use Ecto.Migration

  def change do
    alter table(:rips) do
      add :skip_disc_validation, :boolean, null: false, default: false
    end
  end
end
