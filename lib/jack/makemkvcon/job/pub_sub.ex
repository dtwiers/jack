defmodule Jack.Makemkvcon.Job.PubSub do
  @moduledoc """
  PubSub broadcasting for makemkvcon job progress updates.
  Allows LiveView and other subscribers to receive real-time updates.
  """

  alias Jack.Makemkvcon.State
  alias Phoenix.PubSub

  @pubsub Jack.PubSub
  @prefix "makemkvcon:job:"

  def topic(job_id), do: @prefix <> to_string(job_id)

  @doc """
  Subscribe to progress updates for a specific job.
  """
  def subscribe(job_id) do
    PubSub.subscribe(@pubsub, topic(job_id))
  end

  @doc """
  Unsubscribe from progress updates for a specific job.
  """
  def unsubscribe(job_id) do
    PubSub.unsubscribe(@pubsub, topic(job_id))
  end

  @doc """
  Broadcast a progress update to all subscribers.
  """
  def broadcast_progress(job_id, %State{} = state, line) do
    PubSub.broadcast(@pubsub, topic(job_id), {:makemkvcon_progress, job_id, state, line})
  end

  @doc """
  Broadcast job completion.
  """
  def broadcast_complete(job_id, %State{} = state) do
    PubSub.broadcast(@pubsub, topic(job_id), {:makemkvcon_complete, job_id, state})
  end

  @doc """
  Broadcast job error.
  """
  def broadcast_error(job_id, error) do
    PubSub.broadcast(@pubsub, topic(job_id), {:makemkvcon_error, job_id, error})
  end
end
