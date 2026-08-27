defmodule Jack.Ripper.ProcessTest do
  use ExUnit.Case, async: false

  alias Jack.Ripper.Process, as: RipperProcess
  alias Jack.TestSupport.ApplicationEnv

  test "cancellation interrupts a running stream immediately" do
    ApplicationEnv.put(:jack, :makemkv, executable: "/bin/sh", timeout: 10_000)

    records =
      RipperProcess.stream(
        fn _port -> send(self(), {:ripper_cancelled, :test}) end,
        ["-c", "sleep 10"]
      )
      |> Enum.take(1)

    assert records == [{:cancelled, :test}]
  end

  test "kill terminates the external process group" do
    ApplicationEnv.put(:jack, :makemkv, executable: "/bin/sh", timeout: 10_000)
    parent = self()

    records =
      RipperProcess.stream(
        fn port ->
          send(parent, {:os_pid, Port.info(port, :os_pid)})
          assert :ok = RipperProcess.kill(port)
          send(self(), {:ripper_cancelled, :test})
        end,
        ["-c", "sleep 30"]
      )
      |> Enum.take(1)

    assert records == [{:cancelled, :test}]
    assert_receive {:os_pid, {:os_pid, os_pid}} when is_integer(os_pid)
    refute eventually_alive?(os_pid)
  end

  defp eventually_alive?(os_pid, attempts \\ 10)

  defp eventually_alive?(_os_pid, 0), do: true

  defp eventually_alive?(os_pid, attempts) do
    case System.cmd("kill", ["-0", "--", "-#{os_pid}"], stderr_to_stdout: true) do
      {_output, 0} ->
        Process.sleep(25)
        eventually_alive?(os_pid, attempts - 1)

      {_output, _status} ->
        false
    end
  rescue
    _error -> false
  end
end
