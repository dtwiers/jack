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
  def scan_drives(opts \\ []) do
    drive_number = Keyword.get(opts, :drive, 9999)
    args = build_args(:info, drive_number: drive_number) ++ ["--robot"]

    execute(args, nil)
  end

  @doc """
  Execute makemkvcon to rip specific titles from a disc.
  """
  def rip(drive_index, titles, output_dir, opts \\ []) do
    titles_arg = if is_list(titles), do: Enum.join(titles, ","), else: to_string(titles)

    args =
      build_args(:mkv, drive_number: drive_index, titles: titles_arg, output: output_dir) ++
        ["--robot"]

    execute(args, opts[:callback])
  end

  @doc """
  Execute makemkvcon backup command.
  """
  def backup(drive_index, output_dir, opts \\ []) do
    args = build_args(:backup, drive_number: drive_index, output: output_dir) ++ ["--robot"]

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

    port =
      Port.open({:spawn_executable, executable}, [
        :binary,
        :exit_status,
        {:line, 4096},
        {:args, args}
      ])

    final_state = loop(port, state, callback, "")

    receive do
      {^port, {:exit_status, code}} ->
        %Result{exit_code: code, state: final_state, output: ""}
    after
      100 ->
        %Result{exit_code: -1, state: final_state, output: ""}
    end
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
            new_state = process_line(state, line)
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
        new_state = process_line(state, line)
        if callback, do: callback.(new_state, line)
        loop(port, new_state, callback, output_buffer <> line <> "\n")

      {^port, {:data, {:noeol, data}}} ->
        loop(port, state, callback, output_buffer <> data)

      {^port, {:exit_status, _code}} ->
        state
    end
  end

  defp process_line(state, line) do
    case Output.parse_line(line) do
      nil -> state
      {:unknown, _} -> state
      message -> State.apply_message(state, message)
    end
  end

  defp build_args(:info, opts) do
    drive = Keyword.get(opts, :drive_number, 9999)
    ["-r", "info", "disc:#{drive}"]
  end

  defp build_args(:mkv, opts) do
    drive = Keyword.fetch!(opts, :drive_number)
    titles = Keyword.get(opts, :titles, "all")
    output = Keyword.fetch!(opts, :output)

    ["-r", "mkv", "disc:#{drive}", titles, output]
  end

  defp build_args(:backup, opts) do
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
