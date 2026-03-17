defmodule Jack.Makemkvcon do
  @moduledoc """
  Main API for interacting with makemkvcon.
  """

  alias Jack.Makemkvcon.{Executor, Job, Output, Runner, State}

  @doc """
  Scan all drives and return disc information.
  """
  def scan_drives do
    Executor.scan()
  end

  @doc """
  Scan a specific drive by index.
  """
  def scan_drive(drive_index \\ 0) do
    Executor.info(drive_index)
  end

  @doc """
  Rip titles from a disc.
  """
  def rip(drive_index, titles, output_dir, opts \\ []) do
    Executor.rip(drive_index, titles, output_dir, opts)
  end

  @doc """
  Backup a disc.
  """
  def backup(_drive_index, _output_dir, _opts \\ []) do
    # Backup functionality removed - not needed for current app
    raise "Backup functionality has been removed"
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
  def schedule_backup(_drive, _output_dir, _opts \\ []) do
    raise "Backup functionality has been removed"
  end
end
