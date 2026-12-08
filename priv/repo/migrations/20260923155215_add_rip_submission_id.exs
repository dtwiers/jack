defmodule Jack.Repo.Migrations.AddRipSubmissionId do
  use Ecto.Migration

  def change do
    alter table(:rips) do
      add :submission_id, :uuid
    end

    create index(:rips, [:submission_id])

    create unique_index(:rips, [:submission_id, :title_index], where: "submission_id IS NOT NULL")
  end
end
