defmodule Jack.Ripper.Parser.Messages.StreamInformation do
  @moduledoc "SINFO: stream information message."

  defstruct [:title_index, :stream_index, :id, :code, :value]

  @type t :: %__MODULE__{
          title_index: non_neg_integer(),
          stream_index: non_neg_integer(),
          id: non_neg_integer(),
          code: non_neg_integer(),
          value: String.t()
        }

  @spec new(map()) :: t()
  def new(%{
        title_index: title_index,
        stream_index: stream_index,
        id: id,
        code: code,
        value: value
      }) do
    %__MODULE__{
      title_index: parse_integer(title_index),
      stream_index: parse_integer(stream_index),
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

defimpl Jack.Ripper.StateReducer, for: Jack.Ripper.Parser.Messages.StreamInformation do
  alias Jack.Ripper.Parser.Messages.StreamInformation
  alias Jack.Ripper.State

  # Attribute ID mappings from apdefs.h
  @stream_attributes %{
    1 => :track_type,
    2 => :channel_layout,
    3 => :language_code,
    4 => :language_name,
    5 => :codec_id,
    6 => :codec_name,
    7 => :codec_description,
    8 => :bitrate_mode,
    13 => :bitrate,
    14 => :channel_count,
    17 => :sample_rate,
    18 => :bit_depth,
    19 => :resolution,
    20 => :aspect_ratio,
    21 => :frame_rate,
    22 => :default_track_flag,
    28 => :language_code,
    29 => :language_name,
    30 => :description,
    31 => :info_html,
    33 => :sequence_number,
    38 => :forced_track_flag,
    39 => :default_track,
    40 => :channel_layout_alt,
    42 => :conversion_note
  }

  # Track type code mappings
  @track_types %{
    6201 => :video,
    6202 => :audio,
    6203 => :subtitles
  }

  @impl true
  @doc """
  Updates stream information for the specified title.

  Known attribute IDs are mapped to stream fields:
    - 1: track_type (mapped from code: 6201=:video, 6202=:audio, 6203=:subtitles)
    - 2: channel_layout
    - 3: language_code
    - 4: language_name
    - 5: codec_id
    - 6: codec_name
    - 7: codec_description
    - 8: bitrate_mode
    - 13: bitrate (parsed as integer)
    - 14: channel_count (parsed as integer)
    - 17: sample_rate (parsed as integer)
    - 18: bit_depth (parsed as integer)
    - 19: resolution
    - 20: aspect_ratio
    - 21: frame_rate
    - 22: default_track_flag
    - 28: language_code
    - 29: language_name
    - 30: description
    - 31: info_html (stored in attributes map)
    - 33: sequence_number (stored in attributes map)
    - 38: forced_track_flag
    - 39: default_track
    - 40: channel_layout_alt
    - 42: conversion_note

  Unknown attribute IDs are stored in the stream's attributes map with their original ID.

  Required opts:
    - `:drive_index`: The index of the drive containing the disc.
  """
  def apply(
        %StreamInformation{
          title_index: title_index,
          stream_index: stream_index,
          id: id,
          code: code,
          value: value
        },
        state,
        opts
      ) do
    drive_index = opts[:drive_index] || raise "drive_index required for StreamInformation"

    case @stream_attributes[id] do
      nil ->
        update_stream_attributes(state, drive_index, title_index, stream_index, id, value)

      :track_type ->
        track_type = @track_types[code] || code

        update_stream_field(
          state,
          drive_index,
          title_index,
          stream_index,
          :track_type,
          track_type
        )

      field
      when field in [
             :codec_id,
             :codec_name,
             :codec_description,
             :language_code,
             :language_name,
             :description
           ] ->
        update_stream_field(state, drive_index, title_index, stream_index, field, value)

      :bitrate ->
        update_stream_field(
          state,
          drive_index,
          title_index,
          stream_index,
          :bitrate,
          String.to_integer(value)
        )

      :channel_count ->
        update_stream_field(
          state,
          drive_index,
          title_index,
          stream_index,
          :channel_count,
          String.to_integer(value)
        )

      :sample_rate ->
        update_stream_field(
          state,
          drive_index,
          title_index,
          stream_index,
          :sample_rate,
          String.to_integer(value)
        )

      :bit_depth ->
        update_stream_field(
          state,
          drive_index,
          title_index,
          stream_index,
          :bit_depth,
          String.to_integer(value)
        )

      field
      when field in [
             :channel_layout,
             :bitrate_mode,
             :resolution,
             :aspect_ratio,
             :frame_rate,
             :default_track_flag,
             :forced_track_flag,
             :default_track,
             :channel_layout_alt,
             :conversion_note
           ] ->
        attr_key = Atom.to_string(field)
        update_stream_attributes(state, drive_index, title_index, stream_index, attr_key, value)

      field when field in [:info_html, :sequence_number] ->
        attr_key = Atom.to_string(field)
        update_stream_attributes(state, drive_index, title_index, stream_index, attr_key, value)
    end
  end

  defp update_stream_field(state, drive_index, title_index, stream_index, field, value) do
    {state, _} =
      get_and_update_in(
        state,
        [
          Access.key(:system),
          Access.key(:drives, []),
          Access.at(drive_index),
          Access.key(:disc, %State.Disc{attributes: %{}, titles: %{}}),
          Access.key(:titles, %{}),
          Access.key(title_index, %State.Title{index: title_index, attributes: %{}, streams: []}),
          Access.key(:streams, [])
        ],
        fn streams ->
          case Enum.find_index(streams, fn s -> s.stream_index == stream_index end) do
            nil ->
              stream = %State.Stream{stream_index: stream_index, attributes: %{}}
              {[%{stream | field => value} | streams], streams}

            idx ->
              stream = Enum.at(streams, idx)
              updated_stream = %{stream | field => value}
              {List.replace_at(streams, idx, updated_stream), streams}
          end
        end
      )

    state
  end

  defp update_stream_attributes(state, drive_index, title_index, stream_index, key, value) do
    {state, _} =
      get_and_update_in(
        state,
        [
          Access.key(:system),
          Access.key(:drives, []),
          Access.at(drive_index),
          Access.key(:disc, %State.Disc{attributes: %{}, titles: %{}}),
          Access.key(:titles, %{}),
          Access.key(title_index, %State.Title{index: title_index, attributes: %{}, streams: []}),
          Access.key(:streams, [])
        ],
        fn streams ->
          case Enum.find_index(streams, fn s -> s.stream_index == stream_index end) do
            nil ->
              stream = %State.Stream{stream_index: stream_index, attributes: %{key => value}}
              {[stream | streams], streams}

            idx ->
              stream = Enum.at(streams, idx)
              updated_attrs = Map.put(stream.attributes || %{}, key, value)
              updated_stream = %{stream | attributes: updated_attrs}
              {List.replace_at(streams, idx, updated_stream), streams}
          end
        end
      )

    state
  end
end
