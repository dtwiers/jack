defmodule Jack.Makemkvcon.Executor do
  @moduledoc """
  Behaviour for executing makemkvcon commands.
  Allows mocking in tests via Mox.
  """

  alias Jack.Makemkvcon.State

  @type rip_result :: {:ok, String.t()} | {:error, String.t()}

  @callback scan(opts :: keyword()) :: State.t()
  @callback info(drive :: non_neg_integer(), opts :: keyword()) :: State.t()
  @callback rip(
              drive :: non_neg_integer(),
              titles :: [non_neg_integer()],
              output_path :: String.t(),
              opts :: keyword()
            ) ::
              rip_result()

  @doc """
  Get the executor module to use.
  Can be overridden in config for testing.
  """
  def executor do
    Application.get_env(:jack, :makemkvcon_executor, Jack.Makemkvcon.Executor.Default)
  end

  @doc "Delegate to configured executor"
  def scan(opts \\ []) do
    executor().scan(opts)
  end

  @doc "Delegate to configured executor"
  def info(drive, opts \\ []) do
    executor().info(drive, opts)
  end

  @doc "Delegate rip to configured executor"
  def rip(drive, titles, output_path, opts \\ []) do
    executor().rip(drive, titles, output_path, opts)
  end
end
