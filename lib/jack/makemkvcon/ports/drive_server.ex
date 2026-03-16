defmodule Jack.Makemkvcon.Ports.DriveServer do
  @moduledoc "GenServer for managing makemkvcon drive scanning operations."

  use GenServer
  require Logger

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  @impl true
  def init(opts), do: {:ok, opts}

  def scan(server \\ __MODULE__, scan_args, opts \\ []) do
    timeout = Keyword.get(opts, :timeout, 60_000)
    GenServer.call(server, {:run, :scan, scan_args, opts}, timeout)
  end
end
