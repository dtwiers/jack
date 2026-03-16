defmodule Jack.Makemkvcon.Attributes do
  @moduledoc """
  Attribute ID mappings for makemkvcon output.
  These IDs come from apdefs.h in the MakeMKV open-source package.
  """

  @disc_attributes %{
    1 => :disc_type,
    2 => :disc_name,
    28 => :language_code,
    29 => :language_name,
    30 => :disc_name_alt,
    31 => :source_info_html,
    32 => :volume_name,
    33 => :sequence_number
  }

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

  @track_types %{
    6201 => :video,
    6202 => :audio,
    6203 => :subtitles
  }

  def disc_attribute_name(id), do: Map.get(@disc_attributes, id, id)
  def title_attribute_name(id), do: Map.get(@title_attributes, id, id)
  def stream_attribute_name(id), do: Map.get(@stream_attributes, id, id)
  def track_type(code), do: Map.get(@track_types, code, code)

  def disc_attributes, do: @disc_attributes
  def title_attributes, do: @title_attributes
  def stream_attributes, do: @stream_attributes
  def track_types, do: @track_types
end
