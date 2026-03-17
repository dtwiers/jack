defmodule Jack.Repo.Migrations.AddErrorMessageToRips do
  use Ecto.Migration

  def change do
    alter table(:rips) do
      add :error_message, :text
    end
  end
end
