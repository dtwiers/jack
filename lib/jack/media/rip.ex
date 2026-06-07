defmodule Jack.Media.Rip do
  use Ecto.Schema
  import Ecto.Changeset

  @identity_sources [:imdb, :tmdb, :tvdb]
  @identity_media_kinds [:movie, :series, :episode, :season, :special, :extra]

  schema "rips" do
    field :disc_name, :string
    field :title_name, :string
    field :output_path, :string
    field :file_path, :string
    field :status, Ecto.Enum, values: [:pending, :ripping, :completed, :failed, :cancelled]
    field :drive_index, :integer
    field :title_index, :integer
    field :titles, :map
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
    field :user_id, :id

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(rip, attrs, user_scope) do
    rip
    |> cast(attrs, [
      :disc_name,
      :title_name,
      :output_path,
      :file_path,
      :status,
      :drive_index,
      :title_index,
      :titles,
      :error_message,
      :started_at,
      :finished_at,
      :runtime_seconds,
      :encoding,
      :bit_depth,
      :hdr,
      :resolution
    ])
    |> validate_required([:disc_name, :output_path, :status, :drive_index, :title_index])
    |> put_change(:user_id, user_scope.user.id)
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
