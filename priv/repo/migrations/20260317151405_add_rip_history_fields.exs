defmodule Jack.Repo.Migrations.AddRipHistoryFields do
  use Ecto.Migration

  def change do
    alter table(:rips) do
      add :started_at, :utc_datetime
      add :finished_at, :utc_datetime
      add :runtime_seconds, :integer
      add :encoding, :string
      add :bit_depth, :integer
      add :hdr, :boolean, default: false, null: false
      add :resolution, :string
    end
  end
end
