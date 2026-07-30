defmodule Jack.TestSupport.ApplicationEnv do
  @moduledoc false

  def put(app, key, value) do
    previous = Application.fetch_env(app, key)
    Application.put_env(app, key, value)
    ExUnit.Callbacks.on_exit(fn -> restore(app, key, previous) end)
  end

  def delete(app, key) do
    previous = Application.fetch_env(app, key)
    Application.delete_env(app, key)
    ExUnit.Callbacks.on_exit(fn -> restore(app, key, previous) end)
  end

  defp restore(app, key, {:ok, value}), do: Application.put_env(app, key, value)
  defp restore(app, key, :error), do: Application.delete_env(app, key)
end
