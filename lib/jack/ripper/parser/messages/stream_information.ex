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
        update_stream_attributes(
          state,
          drive_index,
          title_index,
          stream_index,
          :bitrate,
          value
        )

      :channel_count ->
        update_stream_attributes(
          state,
          drive_index,
          title_index,
          stream_index,
          :channel_count,
          String.to_integer(value)
        )

      :sample_rate ->
        update_stream_attributes(
          state,
          drive_index,
          title_index,
          stream_index,
          :sample_rate,
          String.to_integer(value)
        )

      :bit_depth ->
        update_stream_attributes(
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
        update_stream_attributes(state, drive_index, title_index, stream_index, field, value)

      field when field in [:info_html, :sequence_number] ->
        update_stream_attributes(state, drive_index, title_index, stream_index, field, value)
    end
  end

  defp update_stream_field(state, drive_index, title_index, stream_index, field, value) do
    update_stream(state, drive_index, title_index, stream_index, fn stream ->
      %{stream | field => value}
    end)
  end

  defp update_stream_attributes(state, drive_index, title_index, stream_index, key, value) do
    update_stream(state, drive_index, title_index, stream_index, fn stream ->
      %{stream | attributes: Map.put(stream.attributes, key, value)}
    end)
  end

  defp update_stream(state, drive_index, title_index, stream_index, update_fun) do
    State.update_drive_by_index(state, drive_index, fn drive ->
      disc = drive.disc || %State.Disc{attributes: %{}, titles: %{}}

      title =
        Map.get(disc.titles, title_index, %State.Title{
          index: title_index,
          attributes: %{},
          streams: []
        })

      streams =
        case Enum.find_index(title.streams, &(&1.stream_index == stream_index)) do
          nil ->
            [
              update_fun.(%State.Stream{stream_index: stream_index, attributes: %{}})
              | title.streams
            ]

          index ->
            List.update_at(title.streams, index, update_fun)
        end

      updated_title = %{title | streams: streams}
      %{drive | disc: %{disc | titles: Map.put(disc.titles, title_index, updated_title)}}
    end)
  end
end
