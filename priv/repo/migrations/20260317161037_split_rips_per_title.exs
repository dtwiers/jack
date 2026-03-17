defmodule Jack.Repo.Migrations.SplitRipsPerTitle do
  use Ecto.Migration

  def change do
    alter table(:rips) do
      add :title_index, :integer
      add :title_name, :string
      add :file_path, :string
    end
  end
end
