defmodule Jack.Ripper.Parser.Messages.TitleInformation do
  @moduledoc "TINFO: title information message."

  defstruct [:title, :id, :code, :value]

  @type t :: %__MODULE__{
          title: non_neg_integer(),
          id: non_neg_integer(),
          code: non_neg_integer(),
          value: String.t()
        }

  @spec new(map()) :: t()
  def new(%{title: title, id: id, code: code, value: value}) do
    %__MODULE__{
      title: parse_integer(title),
      id: parse_integer(id),
      code: parse_integer(code),
      value: value
    }
  end

  defp parse_integer(value) when is_binary(value) do
    case Integer.parse(value) do
      {int, _} -> int
      :error -> nil
    end
  end

  defp parse_integer(value) when is_integer(value), do: value
  defp parse_integer(_), do: nil
end

defimpl Jack.Ripper.StateReducer, for: Jack.Ripper.Parser.Messages.TitleInformation do
  alias Jack.Ripper.Parser.Messages.TitleInformation
  alias Jack.Ripper.State

  # Attribute ID mappings from apdefs.h
  @title_attributes %{
    2 => :name,
    8 => :chapter_count,
    9 => :duration,
    10 => :size_human,
    11 => :size_bytes,
    16 => :source_file,
    25 => :angle_count,
    26 => :segment_map,
    27 => :output_filename,
    28 => :language_code,
    29 => :language_name,
    30 => :description,
    31 => :info_html,
    33 => :sequence_number
  }

  @impl true
  @doc """
  Updates title information for the specified disc.

  Known attribute IDs are mapped to title fields:
    - 2: name
    - 8: chapter_count
    - 9: duration
    - 10: size_human (stored in attributes map)
    - 11: size_bytes (parsed as integer)
    - 16: source_file
    - 25: angle_count (stored in attributes map)
    - 26: segment_map
    - 27: output_filename
    - 28: language_code
    - 29: language_name
    - 30: description
    - 31: info_html (stored in attributes map)
    - 33: sequence_number (stored in attributes map)

  Unknown attribute IDs are stored in the attributes map with their original ID.

  Required opts:
    - `:drive_index`: The index of the drive containing the disc.
  """
  def apply(%TitleInformation{title: title_index, id: id, value: value}, state, opts) do
    drive_index = opts[:drive_index] || raise "drive_index required for TitleInformation"

    case @title_attributes[id] do
      nil ->
        update_title(state, drive_index, title_index, fn title ->
          %{title | attributes: Map.put(title.attributes, id, value)}
        end)

      :size_bytes ->
        size_bytes = parse_integer(value)

        update_title(state, drive_index, title_index, &%{&1 | size_bytes: size_bytes})

      field
      when field in [
             :name,
             :duration,
             :source_file,
             :segment_map,
             :output_filename,
             :language_code,
             :language_name,
             :description
           ] ->
        update_title(state, drive_index, title_index, &%{&1 | field => value})

      field
      when field in [:chapter_count, :size_human, :angle_count, :info_html, :sequence_number] ->
        update_title(state, drive_index, title_index, fn title ->
          %{title | attributes: Map.put(title.attributes, field, value)}
        end)
    end
  end

  defp update_title(state, drive_index, title_index, update_fun) do
    State.update_drive_by_index(state, drive_index, fn drive ->
      disc = drive.disc || %State.Disc{attributes: %{}, titles: %{}}

      title =
        Map.get(disc.titles, title_index, %State.Title{
          index: title_index,
          attributes: %{},
          streams: []
        })

      updated_title = update_fun.(title)

      %{drive | disc: %{disc | titles: Map.put(disc.titles, title_index, updated_title)}}
    end)
  end

  defp parse_integer(value) when is_binary(value) do
    case Integer.parse(value) do
      {int, _} -> int
      :error -> nil
    end
  end

  defp parse_integer(_), do: nil
end
