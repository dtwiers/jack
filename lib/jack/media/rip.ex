defmodule Jack.Media.Rip do
  use Ecto.Schema
  import Ecto.Changeset

  schema "rips" do
    field :disc_name, :string
    field :output_path, :string
    field :status, Ecto.Enum, values: [:pending, :ripping, :completed, :failed, :cancelled]
    field :drive_index, :integer
    field :titles, :map
    field :error_message, :string
    field :user_id, :id

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(rip, attrs, user_scope) do
    rip
    |> cast(attrs, [:disc_name, :output_path, :status, :drive_index, :titles, :error_message])
    |> validate_required([:disc_name, :output_path, :status, :drive_index])
    |> put_change(:user_id, user_scope.user.id)
  end
end
