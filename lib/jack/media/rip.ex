defmodule Jack.Media.Rip do
  use Ecto.Schema
  import Ecto.Changeset

  @statuses [
    :pending,
    :validating_disc,
    :waiting_for_disc,
    :ripping,
    :retrying,
    :cancelling,
    :completed,
    :failed,
    :cancelled
  ]
  @identity_sources [:imdb, :tmdb, :tvdb]
  @identity_media_kinds [:movie, :series, :episode, :season, :special, :extra]

  schema "rips" do
    field :disc_name, :string
    field :title_name, :string
    field :output_path, :string
    field :file_path, :string
    field :status, Ecto.Enum, values: @statuses
    field :drive_index, :integer
    field :title_index, :integer
    field :error_message, :string
    field :started_at, :utc_datetime
    field :finished_at, :utc_datetime
    field :runtime_seconds, :integer
    field :encoding, :string
    field :bit_depth, :integer
    field :hdr, :boolean, default: false
    field :resolution, :string
    field :identity_source, Ecto.Enum, values: @identity_sources
    field :identity_media_kind, Ecto.Enum, values: @identity_media_kinds
    field :identity_source_id, :string
    field :identity_metadata, :map, default: %{}
    field :identity_locked_at, :utc_datetime
    field :desired_filename, :string
    field :disc_fingerprint, :string
    field :submission_id, Ecto.UUID
    field :disc_snapshot, :map
    field :title_snapshot, :map
    field :current_progress_percent, :integer
    field :overall_progress_percent, :integer
    field :current_task, :string
    field :overall_task, :string
    field :current_attempt, :integer
    field :last_progress_at, :utc_datetime
    field :waiting_for_disc_since, :utc_datetime
    field :cycle_number, :integer, default: 1
    field :active_job_id, :integer
    field :skip_disc_validation, :boolean, default: false
    belongs_to :created_by_user, Jack.Accounts.User
    has_many :attempts, Jack.Media.RipAttempt

    timestamps(type: :utc_datetime)
  end

  @doc false
  def statuses, do: @statuses
  def terminal?(status), do: status in [:completed, :failed, :cancelled]

  def creation_changeset(rip, attrs, user_id) do
    rip
    |> cast(attrs, [
      :disc_name,
      :title_name,
      :output_path,
      :status,
      :drive_index,
      :title_index,
      :skip_disc_validation,
      :disc_fingerprint,
      :disc_snapshot,
      :title_snapshot,
      :identity_source,
      :identity_source_id,
      :identity_media_kind,
      :identity_metadata,
      :identity_locked_at
    ])
    |> validate_required([
      :disc_name,
      :status,
      :drive_index,
      :title_index,
      :disc_fingerprint,
      :disc_snapshot,
      :title_snapshot
    ])
    |> put_change(:created_by_user_id, user_id)
  end

  def lifecycle_changeset(rip, attrs) do
    rip
    |> cast(attrs, [
      :status,
      :error_message,
      :output_path,
      :started_at,
      :finished_at,
      :runtime_seconds,
      :current_progress_percent,
      :overall_progress_percent,
      :current_task,
      :overall_task,
      :current_attempt,
      :last_progress_at,
      :waiting_for_disc_since,
      :cycle_number,
      :active_job_id,
      :skip_disc_validation,
      :encoding,
      :bit_depth,
      :hdr,
      :resolution,
      :file_path
    ])
    |> validate_number(:current_progress_percent,
      greater_than_or_equal_to: 0,
      less_than_or_equal_to: 100
    )
    |> validate_number(:overall_progress_percent,
      greater_than_or_equal_to: 0,
      less_than_or_equal_to: 100
    )
    |> validate_number(:current_attempt, greater_than: 0)
    |> validate_number(:cycle_number, greater_than: 0)
  end

  def progress_changeset(rip, attrs) do
    rip
    |> cast(attrs, [
      :current_progress_percent,
      :overall_progress_percent,
      :current_task,
      :overall_task,
      :last_progress_at
    ])
    |> validate_number(:current_progress_percent,
      greater_than_or_equal_to: 0,
      less_than_or_equal_to: 100
    )
    |> validate_number(:overall_progress_percent,
      greater_than_or_equal_to: 0,
      less_than_or_equal_to: 100
    )
  end

  def identity_changeset(rip, attrs) do
    rip
    |> cast(attrs, [
      :identity_source,
      :identity_source_id,
      :identity_media_kind,
      :identity_metadata,
      :identity_locked_at
    ])
    |> validate_required([:identity_source, :identity_source_id, :identity_media_kind])
    |> validate_identity_source_id()
  end

  def desired_filename_changeset(rip, attrs) do
    rip
    |> cast(attrs, [:desired_filename])
    |> update_change(:desired_filename, &normalize_desired_filename/1)
    |> validate_change(:desired_filename, &validate_desired_filename/2)
  end

  defp normalize_desired_filename(nil), do: nil

  defp normalize_desired_filename(filename) do
    case String.trim(filename) do
      "" -> nil
      filename -> filename
    end
  end

  defp validate_desired_filename(:desired_filename, filename) do
    cond do
      filename in [".", ".."] ->
        [desired_filename: "must be a file name, not a directory"]

      String.contains?(filename, ["/", "\\", <<0>>]) ->
        [desired_filename: "cannot contain path separators"]

      String.ends_with?(String.downcase(filename), ".mkv") ->
        [desired_filename: "omit the .mkv suffix"]

      byte_size(filename) > 251 ->
        [desired_filename: "is too long"]

      true ->
        []
    end
  end

  defp validate_identity_source_id(changeset) do
    source = get_field(changeset, :identity_source)

    case source do
      :imdb ->
        validate_format(changeset, :identity_source_id, ~r/^tt\d+$/)

      :tmdb ->
        validate_format(changeset, :identity_source_id, ~r/^\d+$/)

      :tvdb ->
        validate_format(changeset, :identity_source_id, ~r/^\d+$/)

      _ ->
        changeset
    end
  end
end
