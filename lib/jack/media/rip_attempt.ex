defmodule Jack.Media.RipAttempt do
  use Ecto.Schema
  import Ecto.Changeset

  @statuses [
    :preparing,
    :ripping,
    :validating_output,
    :completed,
    :failed,
    :cancelled,
    :interrupted
  ]
  @validation_results [:pending, :valid, :missing, :empty, :multiple, :unprobeable]

  schema "rip_attempts" do
    belongs_to :rip, Jack.Media.Rip
    field :attempt_number, :integer
    field :cycle_number, :integer
    field :status, Ecto.Enum, values: @statuses
    field :started_at, :utc_datetime
    field :finished_at, :utc_datetime
    field :runtime_seconds, :integer
    field :output_directory, :string
    field :exit_code, :integer
    field :validation_result, Ecto.Enum, values: @validation_results
    field :error_message, :string

    timestamps(type: :utc_datetime)
  end

  def statuses, do: @statuses

  def creation_changeset(attempt, attrs) do
    attempt
    |> cast(attrs, [:rip_id, :attempt_number, :cycle_number, :status, :output_directory])
    |> validate_required([:rip_id, :attempt_number, :cycle_number, :status, :output_directory])
    |> validate_number(:attempt_number, greater_than: 0)
    |> validate_number(:cycle_number, greater_than: 0)
    |> foreign_key_constraint(:rip_id)
    |> unique_constraint([:rip_id, :attempt_number])
  end

  def completion_changeset(attempt, attrs) do
    attempt
    |> cast(attrs, [
      :status,
      :started_at,
      :finished_at,
      :runtime_seconds,
      :exit_code,
      :validation_result,
      :error_message
    ])
    |> validate_required([:status])
  end
end
