defmodule Jack.Ripper.Process do
  @moduledoc false

  @behaviour Jack.Ripper.ProcessAPI
  @behaviour Jack.Ripper.ProcessRunner
  @timeout 15_000
  @binary_name "makemkvcon"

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
        {:running, port, ""}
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
    executable = System.find_executable(@binary_name) || @binary_name

    Port.open({:spawn_executable, executable}, [
      :binary,
      :exit_status,
      line: 16_384,
      args: args
    ])
  end

  defp handle_messages({:running, port, buffer}) do
    receive do
      {^port, {:data, {:noeol, data}}} ->
        {[], {:running, port, buffer <> data}}

      {^port, {:data, {:eol, line}}} ->
        {[{:line, buffer <> line}], {:running, port, ""}}

      {^port, {:exit_status, code}} ->
        {
          case buffer do
            "" -> [{:exit, code}]
            _ -> [{:line, buffer}, {:exit, code}]
          end,
          {:done, port}
        }
    after
      @timeout ->
        {[{:timeout_exceeded, @timeout}], {:done, port}}
    end
  end

  defp handle_messages({:done, port}), do: {:halt, {:done, port}}

  defp dispose_port({:running, port, _buffer}) do
    if Port.info(port), do: Port.close(port)
  end

  defp dispose_port({:done, port}) do
    if Port.info(port), do: Port.close(port)
  end
end
