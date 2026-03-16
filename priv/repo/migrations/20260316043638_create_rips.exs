defmodule Jack.Repo.Migrations.CreateRips do
  use Ecto.Migration

  def change do
    create table(:rips) do
      add :disc_name, :string
      add :output_path, :string
      add :status, :string
      add :drive_index, :integer
      add :titles, :map
      add :user_id, references(:users, type: :id, on_delete: :delete_all)

      timestamps(type: :utc_datetime)
    end

    create index(:rips, [:user_id])
  end
end
