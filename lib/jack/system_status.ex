defmodule Jack.SystemStatus do
  @moduledoc """
  SystemStatus is a GenServer that holds current overall system state.
  It powers the StatusBar liveview, which is its main responsibility.
  It takes state from drive status, rip status, encode status, etc.
  """

  use GenServer
  require Logger


  defstruct [
    drives: []
  ]
end
