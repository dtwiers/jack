defmodule Jack.Makemkvcon.Runner do
  @moduledoc """
  Streaming execution of makemkvcon commands with real-time state updates.
  Uses Port for line-by-line output processing.
  """

  alias Jack.Makemkvcon.{Output, State}

  @binary_name "makemkvcon"

  defmodule Result do
    @moduledoc "Result of a makemkvcon command execution."

    defstruct [:exit_code, :state, :output]

    @type t :: %__MODULE__{
            exit_code: non_neg_integer(),
            state: State.t(),
            output: String.t()
          }
  end

  @doc """
  Execute makemkvcon info command to scan drives.
  Returns a Result struct with the final state.
  """
  def scan_drives(callback \\ nil) do
    args = build_args(:scan)
    execute(args, callback)
  end

  @doc """
  Execute makemkvcon info command to scan drives.
  Returns a Result struct with the final state.
  """
  def get_drive_info(drive_number, callback \\ nil) do
    args = build_args(:info, drive_number)
    execute(args, callback)
  end

  @doc """
  Execute makemkvcon to rip specific titles from a disc.
  """
  def rip(drive_index, titles, output_dir, opts \\ []) do
    titles_arg = if is_list(titles), do: Enum.join(titles, ","), else: to_string(titles)
    args = build_args(:mkv, drive_number: drive_index, titles: titles_arg, output: output_dir)
    execute(args, opts[:callback])
  end

  @doc """
  Execute makemkvcon backup command.
  """
  def backup(drive_index, output_dir, opts \\ []) do
    args = build_args(:backup, drive_number: drive_index, output: output_dir)
    args = if opts[:decrypt], do: args ++ ["--decrypt"], else: args
    execute(args, opts[:callback])
  end

  @doc """
  Execute makemkvcon with custom arguments.
  Calls callback with {state, line} for each line of output.
  """
  def execute(args, callback) do
    state = State.new()
    state = %{state | operation: %{state.operation | command: extract_command(args)}}

    executable = System.find_executable(@binary_name) || @binary_name
    require Logger
    Logger.debug("STARTING #{@binary_name} with arguments #{inspect(args)}")

    port =
      Port.open({:spawn_executable, executable}, [
        :binary,
        :exit_status,
        {:line, 4096},
        {:args, args}
      ])

    os_pid = port |> Port.info() |> Keyword.get(:os_pid)
    if callback, do: callback.({:port_opened, port, os_pid})

    {final_state, exit_code} = loop(port, state, callback, "")

    %Result{exit_code: exit_code, state: final_state, output: ""}
  end

  @doc """
  Execute makemkvcon and return a stream of state updates.
  Useful for LiveView or other reactive contexts.
  """
  def stream(args) do
    executable = System.find_executable(@binary_name) || @binary_name

    Stream.resource(
      fn ->
        port =
          Port.open({:spawn_executable, executable}, [
            :binary,
            :exit_status,
            {:line, 4096},
            {:args, args}
          ])

        {port, State.new(), ""}
      end,
      fn {port, state, buffer} ->
        receive do
          {^port, {:data, {:eol, line}}} ->
            message = Output.parse_line(line)
            new_state = apply_message(state, message)
            {[new_state], {port, new_state, ""}}

          {^port, {:exit_status, code}} ->
            final_state = %{
              state
              | operation: %{state.operation | phase: if(code == 0, do: :completed, else: :error)}
            }

            {:halt, {port, final_state, ""}}

          {^port, {:data, {:noeol, data}}} ->
            {[], {port, state, buffer <> data}}
        after
          5000 ->
            {:halt, {port, state, buffer}}
        end
      end,
      fn {port, _state, _buffer} ->
        Port.close(port)
      end
    )
  end

  defp loop(port, state, callback, output_buffer) do
    receive do
      {^port, {:data, {:eol, line}}} ->
        require Logger
        Logger.debug("RAW line: #{inspect(line)}")
        message = Output.parse_line(line)
        new_state = apply_message(state, message)
        if callback, do: callback.({:progress, new_state, message})
        loop(port, new_state, callback, output_buffer <> line <> "\n")

      {^port, {:data, {:noeol, data}}} ->
        require Logger
        Logger.debug("RAW noeol: #{inspect(data)}")
        loop(port, state, callback, output_buffer <> data)

      {^port, {:exit_status, code}} ->
        require Logger

        if code != 0 do
          Logger.warning("Makemkvcon exit status: #{inspect(code)}")
        else
          Logger.debug("Makemkvcon exit status: #{inspect(code)}")
        end

        {state, code}
    end
  end

  defp apply_message(state, nil), do: state
  defp apply_message(state, {:unknown, _}), do: state
  defp apply_message(state, message), do: State.apply_message(state, message)

  @doc "Build makemkvcon arguments for a given command type"
  def build_args(type, opts \\ [])

  def build_args(:info, drive_number) when is_integer(drive_number) do
    ["-r", "--noscan", "--message=-stdout", "--progress=-stdout", "info", "disc:#{drive_number}"]
  end

  def build_args(:scan, _opts) do
    ["-r", "--message=-stdout", "--progress=-stdout", "info", "disc:9999"]
  end

  def build_args(:mkv, opts) do
    drive = Keyword.fetch!(opts, :drive_number)
    titles = Keyword.get(opts, :titles, "all")
    output = Keyword.fetch!(opts, :output)

    [
      "-r",
      "--noscan",
      "--message=-stdout",
      "--progress=-stdout",
      "mkv",
      "disc:#{drive}",
      titles,
      output
    ]
  end

  def build_args(:backup, opts) do
    drive = Keyword.fetch!(opts, :drive_number)
    output = Keyword.fetch!(opts, :output)

    ["-r", "backup", "disc:#{drive}", output]
  end

  defp extract_command(args) do
    cond do
      "info" in args -> :info
      "mkv" in args -> :mkv
      "backup" in args -> :backup
      "stream" in args -> :stream
      true -> nil
    end
  end
end
