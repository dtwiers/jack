defmodule Jack.Makemkvcon.Executor do
  @moduledoc """
  Behaviour for executing makemkvcon commands.
  Allows mocking in tests via Mox.
  """

  @callback info(drive :: non_neg_integer(), opts :: keyword()) :: String.t()

  @doc """
  Get the executor module to use.
  Can be overridden in config for testing.
  """
  def executor do
    Application.get_env(:jack, :makemkvcon_executor, Jack.Makemkvcon.Executor.Default)
  end

  @doc "Delegate to configured executor"
  def info(drive, opts \\ []) do
    executor().info(drive, opts)
  end
end
