defmodule Jack.Repo.Migrations.RebuildRipExecution do
  use Ecto.Migration

  def up do
    execute("DELETE FROM rips")

    drop_if_exists index(:rips, [:user_id])
    drop_if_exists index(:rips, [:user_id, :identity_source, :identity_source_id])

    execute("ALTER TABLE rips DROP CONSTRAINT IF EXISTS rips_user_id_fkey")

    rename table(:rips), :user_id, to: :created_by_user_id

    alter table(:rips) do
      modify :created_by_user_id, references(:users, on_delete: :nilify_all), null: true
      remove :titles

      add :disc_fingerprint, :string, null: false
      add :disc_snapshot, :map, null: false
      add :title_snapshot, :map, null: false
      add :current_progress_percent, :integer
      add :overall_progress_percent, :integer
      add :current_task, :string
      add :overall_task, :string
      add :current_attempt, :integer
      add :last_progress_at, :utc_datetime
      add :waiting_for_disc_since, :utc_datetime
      add :cycle_number, :integer, null: false, default: 1
      add :active_job_id, :bigint
    end

    create index(:rips, [:created_by_user_id])
    create index(:rips, [:status])
    create index(:rips, [:disc_fingerprint])
    create index(:rips, [:disc_fingerprint, :title_index])

    create constraint(:rips, :rips_current_progress_percent_range,
             check:
               "current_progress_percent IS NULL OR current_progress_percent BETWEEN 0 AND 100"
           )

    create constraint(:rips, :rips_overall_progress_percent_range,
             check:
               "overall_progress_percent IS NULL OR overall_progress_percent BETWEEN 0 AND 100"
           )

    create constraint(:rips, :rips_current_attempt_positive,
             check: "current_attempt IS NULL OR current_attempt > 0"
           )

    create constraint(:rips, :rips_cycle_number_positive, check: "cycle_number > 0")

    create table(:rip_attempts) do
      add :rip_id, references(:rips, on_delete: :delete_all), null: false
      add :attempt_number, :integer, null: false
      add :cycle_number, :integer, null: false
      add :status, :string, null: false
      add :started_at, :utc_datetime
      add :finished_at, :utc_datetime
      add :runtime_seconds, :integer
      add :output_directory, :string, null: false
      add :exit_code, :integer
      add :validation_result, :string
      add :error_message, :string

      timestamps(type: :utc_datetime)
    end

    create index(:rip_attempts, [:rip_id])
    create unique_index(:rip_attempts, [:rip_id, :attempt_number])

    create constraint(:rip_attempts, :rip_attempts_attempt_number_positive,
             check: "attempt_number > 0"
           )

    create constraint(:rip_attempts, :rip_attempts_cycle_number_positive,
             check: "cycle_number > 0"
           )
  end

  def down do
    drop table(:rip_attempts)

    drop_if_exists constraint(:rips, :rips_cycle_number_positive)
    drop_if_exists constraint(:rips, :rips_current_attempt_positive)
    drop_if_exists constraint(:rips, :rips_overall_progress_percent_range)
    drop_if_exists constraint(:rips, :rips_current_progress_percent_range)
    drop_if_exists index(:rips, [:disc_fingerprint, :title_index])
    drop_if_exists index(:rips, [:disc_fingerprint])
    drop_if_exists index(:rips, [:status])
    drop_if_exists index(:rips, [:created_by_user_id])

    alter table(:rips) do
      remove :active_job_id
      remove :cycle_number
      remove :waiting_for_disc_since
      remove :last_progress_at
      remove :current_attempt
      remove :overall_task
      remove :current_task
      remove :overall_progress_percent
      remove :current_progress_percent
      remove :title_snapshot
      remove :disc_snapshot
      remove :disc_fingerprint
      add :titles, :map
    end

    execute("ALTER TABLE rips DROP CONSTRAINT IF EXISTS rips_created_by_user_id_fkey")
    rename table(:rips), :created_by_user_id, to: :user_id

    alter table(:rips) do
      modify :user_id, references(:users, on_delete: :delete_all)
    end

    create index(:rips, [:user_id])
    create index(:rips, [:user_id, :identity_source, :identity_source_id])
  end
end
