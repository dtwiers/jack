defmodule Jack.Makemkvcon.Job do
  @moduledoc """
  Oban job for executing makemkvcon operations.
  Uses the :rip queue with concurrency 1 and 5s cooldown.
  """

  use Oban.Worker, queue: :rip, max_attempts: 3

  alias Jack.Makemkvcon.Job.PubSub
  alias Jack.Makemkvcon.Runner

  @type operation :: :info | :mkv | :backup

  @doc """
  Schedule an info/scan job.
  """
  def schedule_info(opts \\ []) do
    schedule(%{operation: :info, drive: Keyword.get(opts, :drive, 0)}, opts)
  end

  @doc """
  Schedule an MKV rip job.
  """
  def schedule_rip(drive, titles, output_dir, opts \\ []) do
    schedule(
      %{
        operation: :mkv,
        drive: drive,
        titles: if(is_list(titles), do: Enum.join(titles, ","), else: to_string(titles)),
        output_dir: output_dir
      },
      opts
    )
  end

  @doc """
  Schedule a backup job.
  """
  def schedule_backup(drive, output_dir, opts \\ []) do
    schedule(
      %{
        operation: :backup,
        drive: drive,
        output_dir: output_dir,
        decrypt: Keyword.get(opts, :decrypt, false)
      },
      opts
    )
  end

  defp schedule(args, opts) do
    __MODULE__.new(args, schedule_in: Keyword.get(opts, :in, 0))
    |> Oban.insert()
  end

  @impl Oban.Worker
  def perform(%Oban.Job{args: args} = job) do
    operation = String.to_existing_atom(args["operation"])
    job_id = job.id

    callback = fn state, line ->
      PubSub.broadcast_progress(job_id, state, line)
    end

    result = execute_operation(operation, args, callback)

    case result.exit_code do
      0 -> {:ok, %{state: result.state}}
      code -> {:error, "makemkvcon exited with code #{code}"}
    end
  end

  defp execute_operation(:info, args, callback) do
    Runner.get_drive_info(drive: args["drive"], callback: callback)
  end

  defp execute_operation(:mkv, args, callback) do
    Runner.rip(
      args["drive"],
      args["titles"],
      args["output_dir"],
      callback: callback
    )
  end

  defp execute_operation(:backup, args, callback) do
    Runner.backup(
      args["drive"],
      args["output_dir"],
      decrypt: args["decrypt"],
      callback: callback
    )
  end
end
