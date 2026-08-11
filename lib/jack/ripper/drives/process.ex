defmodule Jack.Ripper.Process do
  @moduledoc false

  @behaviour Jack.Ripper.ProcessAPI
  @behaviour Jack.Ripper.ProcessRunner
  @default_timeout 15_000
  @default_binary_name "makemkvcon"

  @impl true
  def stream(args) do
    stream(fn _port -> :ok end, args)
  end

  @impl true
  def stream(on_port_open, args) when is_function(on_port_open, 1) do
    Stream.resource(
      fn ->
        port = open_port(args)
        on_port_open.(port)
        {:running, port, "", timeout()}
      end,
      &handle_messages/1,
      &dispose_port/1
    )
  end

  @impl true
  def kill(port) do
    if Port.info(port), do: Port.close(port)
    :ok
  end

  defp open_port(args) do
    executable = configured_executable()

    Port.open({:spawn_executable, executable}, [
      :binary,
      :exit_status,
      line: 16_384,
      args: args
    ])
  end

  defp handle_messages({:running, port, buffer, timeout}) do
    receive do
      {^port, {:data, {:noeol, data}}} ->
        {[], {:running, port, buffer <> data, timeout}}

      {^port, {:data, {:eol, line}}} ->
        {[{:line, buffer <> line}], {:running, port, "", timeout}}

      {^port, {:exit_status, code}} ->
        {
          case buffer do
            "" -> [{:exit, code}]
            _ -> [{:line, buffer}, {:exit, code}]
          end,
          {:done, port}
        }
    after
      timeout ->
        {[{:timeout_exceeded, timeout}], {:done, port}}
    end
  end

  defp handle_messages({:done, port}), do: {:halt, {:done, port}}

  defp dispose_port({:running, port, _buffer, _timeout}) do
    if Port.info(port), do: Port.close(port)
  end

  defp dispose_port({:done, port}) do
    if Port.info(port), do: Port.close(port)
  end

  defp configured_executable do
    config_value(
      :executable,
      System.find_executable(@default_binary_name) || @default_binary_name
    )
  end

  defp timeout do
    case config_value(:timeout, @default_timeout) do
      timeout when is_integer(timeout) and timeout > 0 -> timeout
      _ -> @default_timeout
    end
  end

  defp config_value(key, default) do
    :jack
    |> Application.get_env(:makemkv, [])
    |> Keyword.get(key, default)
  end
end
