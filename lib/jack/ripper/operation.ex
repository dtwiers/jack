defmodule Jack.Ripper.Operation do
  @moduledoc false

  use TypedStruct

  @type kind :: :scan | :info | :rip

  typedstruct do
    field :kind, kind(), enforce: true
    field :drive_index, non_neg_integer() | nil
    field :port, port(), enforce: false
    field :owner_pid, pid(), enforce: false
    field :status, :running | :completed | :cancelled, default: :running
  end
end
