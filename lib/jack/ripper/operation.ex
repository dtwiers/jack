defmodule Jack.Ripper.Operation do
  @moduledoc false

  use TypedStruct

  @type id :: reference()
  @type kind :: :scan | :info | :validation | :rip

  typedstruct do
    field :id, id() | nil, default: nil
    field :kind, kind(), enforce: true
    field :drive_index, non_neg_integer() | nil
    field :port, port(), enforce: false
    field :owner_pid, pid(), enforce: false
    field :status, :running | :completed | :cancelled, default: :running
    field :rip_id, pos_integer() | nil, enforce: false
    field :attempt_number, pos_integer(), enforce: false
  end
end
