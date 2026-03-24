defmodule Jack.Ripper.Coordinator do
  @moduledoc false # until I figure out what it all does

  use GenServer
  alias Jack.Ripper.ProcessAPI
  require Logger
  use TypedStruct

  typedstruct do
    field :drives, list(DriveState.t())
  end

  @impl true
  def init(_args) do
    
  end
end
