defmodule Jack.Repo.Migrations.AddDesiredFilenameToRips do
  use Ecto.Migration

  def change do
    alter table(:rips) do
      add :desired_filename, :string
    end
  end
end
