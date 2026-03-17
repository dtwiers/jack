defmodule Jack.Makemkvcon do
  @moduledoc """
  Main API for interacting with makemkvcon.
  """

  alias Jack.Makemkvcon.Job
  alias Jack.Makemkvcon.Output
  alias Jack.Makemkvcon.Runner
  alias Jack.Makemkvcon.State

  @doc """
  Scan all drives and return disc information.
  """
  def scan_drives do
    Runner.scan_drives()
  end

  @doc """
  Scan a specific drive by index.
  """
  def scan_drive(drive_index \\ 0) do
    Runner.get_drive_info(drive: drive_index)
  end

  @doc """
  Rip titles from a disc.
  """
  def rip(drive_index, titles, output_dir, opts \\ []) do
    Runner.rip(drive_index, titles, output_dir, opts)
  end

  @doc """
  Backup a disc.
  """
  def backup(drive_index, output_dir, opts \\ []) do
    Runner.backup(drive_index, output_dir, opts)
  end

  @doc """
  Get a stream of state updates for real-time monitoring.
  Useful for LiveView or other reactive contexts.
  """
  def stream(args) do
    Runner.stream(args)
  end

  @doc """
  Parse raw makemkvcon output into structured data.
  """
  def parse_output(output) when is_binary(output) do
    Output.parse_output(output)
  end

  @doc """
  Accumulate state from raw makemkvcon output.
  """
  def accumulate_state(output, initial_state \\ nil) when is_binary(output) do
    Output.accumulate_state(output, initial_state)
  end

  @doc """
  Create a new state accumulator.
  """
  def new_state do
    State.new()
  end

  @doc """
  Apply a parsed message to a state.
  """
  def apply_message(%State{} = state, message) do
    State.apply_message(state, message)
  end

  @doc """
  Schedule an info/scan job via Oban.
  """
  def schedule_info(opts \\ []) do
    Job.schedule_info(opts)
  end

  @doc """
  Schedule an MKV rip job via Oban.
  """
  def schedule_rip(drive, titles, output_dir, opts \\ []) do
    Job.schedule_rip(drive, titles, output_dir, opts)
  end

  @doc """
  Schedule a backup job via Oban.
  """
  def schedule_backup(drive, output_dir, opts \\ []) do
    Job.schedule_backup(drive, output_dir, opts)
  end
end
