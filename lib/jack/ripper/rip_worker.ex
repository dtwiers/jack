defmodule Jack.Ripper.RipWorker do
  @moduledoc false

  use Oban.Worker,
    queue: :rip,
    max_attempts: 1,
    unique: [
      fields: [:args],
      keys: [:rip_id],
      states: [:available, :scheduled, :executing, :retryable]
    ]

  alias Jack.Ripper.Execution

  @impl Oban.Worker
  def perform(job), do: Execution.perform(job)
end
