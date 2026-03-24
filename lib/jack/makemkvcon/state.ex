defmodule Jack.Makemkvcon.State do
  @moduledoc """
  State accumulator for makemkvcon output.
  Ingests parsed messages and builds up a complete state incrementally.
  """

  alias Jack.Makemkvcon.Attributes

  defmodule Drive do
    @moduledoc "Drive information from DRV messages."

    defstruct [
      :index,
      :status,
      :disc_type,
      :device_name,
      :drive_name,
      :disc
    ]

    @type status :: :empty | :open | :closed | :loading | :not_attached
    @type disc_type :: :cd | :dvd | :blu_ray | nil

    @type t :: %__MODULE__{
            index: non_neg_integer(),
            status: status(),
            disc_type: disc_type(),
            device_name: String.t() | nil,
            drive_name: String.t() | nil,
            disc: Disc.t() | nil
          }
  end

  defmodule Stream do
    @moduledoc "Stream information from SINFO messages."

    defstruct [
      :title_index,
      :stream_index,
      :track_type,
      :codec_id,
      :codec_name,
      :codec_description,
      :language_code,
      :language_name,
      :description,
      :attributes
    ]

    @type t :: %__MODULE__{
            title_index: non_neg_integer(),
            stream_index: non_neg_integer(),
            track_type: :video | :audio | :subtitles | atom(),
            codec_id: String.t() | nil,
            codec_name: String.t() | nil,
            codec_description: String.t() | nil,
            language_code: String.t() | nil,
            language_name: String.t() | nil,
            description: String.t() | nil,
            attributes: %{non_neg_integer() => String.t()}
          }
  end

  defmodule Title do
    @moduledoc "Title information from TINFO messages."

    defstruct [
      :index,
      :name,
      :duration,
      :size_bytes,
      :source_file,
      :output_filename,
      :segment_map,
      :attributes,
      :streams
    ]

    @type t :: %__MODULE__{
            index: non_neg_integer(),
            name: String.t() | nil,
            duration: String.t() | nil,
            size_bytes: non_neg_integer() | nil,
            source_file: String.t() | nil,
            output_filename: String.t() | nil,
            segment_map: String.t() | nil,
            attributes: %{non_neg_integer() => String.t()},
            streams: [Stream.t()]
          }
  end

  defmodule Disc do
    @moduledoc "Disc information from CINFO messages."

    defstruct [
      :disc_type,
      :disc_name,
      :volume_name,
      :language_code,
      :language_name,
      :title_count,
      :attributes,
      :titles
    ]

    @type t :: %__MODULE__{
            disc_type: String.t() | nil,
            disc_name: String.t() | nil,
            volume_name: String.t() | nil,
            language_code: String.t() | nil,
            language_name: String.t() | nil,
            title_count: non_neg_integer() | nil,
            attributes: %{non_neg_integer() => String.t()},
            titles: %{non_neg_integer() => Title.t()}
          }
  end

  defmodule ProgressTask do
    @moduledoc "Progress task information from PRGT/PRGC messages."

    defstruct [:code, :id, :name]

    @type t :: %__MODULE__{
            code: non_neg_integer(),
            id: non_neg_integer(),
            name: String.t()
          }
  end

  defmodule Progress do
    @moduledoc "Progress information from PRGV messages."

    defstruct [:total, :current, :values]

    @type t :: %__MODULE__{
            total: ProgressTask.t() | nil,
            current: ProgressTask.t() | nil,
            values:
              %{current: non_neg_integer(), total: non_neg_integer(), max: non_neg_integer()}
              | nil
          }
  end

  defmodule Operation do
    @moduledoc "Current operation state."

    defstruct [:phase, :command, :drive_index, :output_path]

    @type phase :: :idle | :scanning | :opening | :processing | :saving | :completed | :error

    @type t :: %__MODULE__{
            phase: phase(),
            command: :info | :mkv | :backup | :stream | nil,
            drive_index: non_neg_integer() | nil,
            output_path: String.t() | nil
          }
  end

  defmodule ScanProgress do
    @moduledoc "Global scan progress state."

    defstruct [
      :messages,
      :progress,
      :errors
    ]
  end

  defstruct [
    :operation,
    :drives,
    :scan_progress,
    :messages,
    :progress,
    :current_title_index,
    :current_stream_index,
    :errors,
    :loading_drive
  ]

  @type t :: %__MODULE__{
          operation: Operation.t(),
          drives: %{non_neg_integer() => Drive.t()},
          messages: [map()],
          progress: Progress.t() | nil,
          current_title_index: non_neg_integer() | nil,
          current_stream_index: non_neg_integer() | nil,
          errors: [String.t()],
          loading_drive: non_neg_integer() | nil
        }

  def new do
    %__MODULE__{
      operation: %Operation{phase: :idle},
      drives: %{},
      messages: [],
      progress: %Progress{},
      current_title_index: nil,
      current_stream_index: nil,
      errors: [],
      loading_drive: nil
    }
  end

  def apply_message(state, %Jack.Makemkvcon.Messages.DriveScanMessage{} = msg),
    do: apply_drive_message(state, msg)

  def apply_message(state, %Jack.Makemkvcon.Messages.DiscInfoOutputMessage{} = msg),
    do: apply_title_count(state, msg)

  def apply_message(state, %Jack.Makemkvcon.Messages.DiscInformation{} = msg),
    do: apply_disc_info(state, msg)

  def apply_message(state, %Jack.Makemkvcon.Messages.TitleInformation{} = msg),
    do: apply_title_info(state, msg)

  def apply_message(state, %Jack.Makemkvcon.Messages.StreamInformation{} = msg),
    do: apply_stream_info(state, msg)

  def apply_message(state, %Jack.Makemkvcon.Messages.CurrentProgressTitle{} = msg),
    do: apply_current_progress(state, msg)

  def apply_message(state, %Jack.Makemkvcon.Messages.TotalProgressTitle{} = msg),
    do: apply_total_progress(state, msg)

  def apply_message(state, %Jack.Makemkvcon.Messages.ProgressBarValues{} = msg),
    do: apply_progress_values(state, msg)

  def apply_message(state, %Jack.Makemkvcon.Messages.Message{code: code} = msg)
      when code in [5011, 5012, 5013, 5014],
      do: apply_operation_message(state, msg)

  def apply_message(state, %Jack.Makemkvcon.Messages.Message{} = msg),
    do: %{state | messages: [msg | state.messages]}

  def apply_message(state, _), do: state

  defp apply_drive_message(state, %{index: index} = msg) do
    drive = %Drive{
      index: index,
      status: msg.status,
      disc_type: msg.disc_type,
      device_name: msg.device_name,
      drive_name: msg.drive_name,
      disc_name: msg.disc_name
    }

    %{state | drives: Map.put(state.drives, index, drive)}
  end

  defp apply_title_count(state, %{count: count}) do
    disc = state.disc || %Disc{attributes: %{}, titles: %{}}
    %{state | disc: %{disc | title_count: count}}
  end

  defp apply_disc_info(state, %{id: id, code: _code, value: value}) do
    disc = state.disc || %Disc{attributes: %{}, titles: %{}}
    attributes = Map.put(disc.attributes, id, value)
    disc = apply_disc_attribute(%{disc | attributes: attributes}, id, value)
    %{state | disc: disc}
  end

  defp apply_disc_attribute(disc, 1, value), do: %{disc | disc_type: value}
  defp apply_disc_attribute(disc, 2, value), do: %{disc | disc_name: value}
  defp apply_disc_attribute(disc, 32, value), do: %{disc | volume_name: value}
  defp apply_disc_attribute(disc, 28, value), do: %{disc | language_code: value}
  defp apply_disc_attribute(disc, 29, value), do: %{disc | language_name: value}
  defp apply_disc_attribute(disc, _id, _value), do: disc

  defp apply_title_info(state, %{title: title_idx, id: id, code: _code, value: value}) do
    state = ensure_title(state, title_idx)
    disc = state.disc

    title =
      Map.get(disc.titles, title_idx, %Title{index: title_idx, attributes: %{}, streams: []})

    attributes = Map.put(title.attributes, id, value)
    title = apply_title_attribute(%{title | attributes: attributes}, id, value)
    titles = Map.put(disc.titles, title_idx, title)
    %{state | disc: %{disc | titles: titles}, current_title_index: title_idx}
  end

  defp ensure_title(state, title_idx) do
    disc = state.disc || %Disc{attributes: %{}, titles: %{}}

    titles =
      Map.put_new(disc.titles, title_idx, %Title{index: title_idx, attributes: %{}, streams: []})

    %{state | disc: %{disc | titles: titles}}
  end

  defp apply_title_attribute(title, 2, value), do: %{title | name: value}
  defp apply_title_attribute(title, 9, value), do: %{title | duration: value}
  defp apply_title_attribute(title, 11, value), do: %{title | size_bytes: parse_int(value)}
  defp apply_title_attribute(title, 16, value), do: %{title | source_file: value}
  defp apply_title_attribute(title, 27, value), do: %{title | output_filename: value}
  defp apply_title_attribute(title, 26, value), do: %{title | segment_map: value}
  defp apply_title_attribute(title, _id, _value), do: title

  defp parse_int(str) when is_binary(str) do
    case Integer.parse(str) do
      {n, _} -> n
      :error -> nil
    end
  end

  defp parse_int(_), do: nil

  defp apply_stream_info(state, %{
         title_index: title_idx,
         stream_index: stream_idx,
         id: id,
         code: code,
         value: value
       }) do
    state = ensure_title(state, title_idx)
    disc = state.disc

    title =
      Map.get(disc.titles, title_idx, %Title{index: title_idx, attributes: %{}, streams: []})

    stream = find_or_create_stream(title.streams, stream_idx)
    stream = apply_stream_attribute(stream, title_idx, stream_idx, id, code, value)

    streams = update_streams(title.streams, stream)
    titles = Map.put(disc.titles, title_idx, %{title | streams: streams})

    %{
      state
      | disc: %{disc | titles: titles},
        current_title_index: title_idx,
        current_stream_index: stream_idx
    }
  end

  defp find_or_create_stream(streams, stream_idx) do
    Enum.find(streams, fn s -> s.stream_index == stream_idx end) ||
      %Stream{stream_index: stream_idx, attributes: %{}}
  end

  defp update_streams(streams, stream) do
    idx = Enum.find_index(streams, fn s -> s.stream_index == stream.stream_index end)

    case idx do
      nil -> streams ++ [stream]
      i -> List.replace_at(streams, i, stream)
    end
  end

  defp apply_stream_attribute(stream, title_idx, stream_idx, id, code, value) do
    stream = %{stream | title_index: title_idx, stream_index: stream_idx}
    attributes = Map.put(stream.attributes || %{}, id, value)
    stream = %{stream | attributes: attributes}
    apply_stream_field(stream, id, code, value)
  end

  defp apply_stream_field(stream, 1, code, _value) do
    track_type = Attributes.track_type(code)
    %{stream | track_type: track_type}
  end

  defp apply_stream_field(stream, 5, _code, value), do: %{stream | codec_id: value}
  defp apply_stream_field(stream, 6, _code, value), do: %{stream | codec_name: value}
  defp apply_stream_field(stream, 7, _code, value), do: %{stream | codec_description: value}
  defp apply_stream_field(stream, 28, _code, value), do: %{stream | language_code: value}
  defp apply_stream_field(stream, 29, _code, value), do: %{stream | language_name: value}
  defp apply_stream_field(stream, 30, _code, value), do: %{stream | description: value}
  defp apply_stream_field(stream, _id, _code, _value), do: stream

  defp apply_current_progress(state, message) do
    progress = state.progress || %Progress{}
    %{state | progress: %{progress | current: message}}
  end

  defp apply_total_progress(state, message) do
    progress = state.progress || %Progress{}
    %{state | progress: %{progress | total: message}}
  end

  defp apply_progress_values(state, message) do
    progress = state.progress || %Progress{}

    values = %{
      current: message.current,
      total: message.total,
      max: message.max,
      normalized_current: message.normalized_current,
      normalized_total: message.normalized_total
    }

    %{state | progress: %{progress | values: values}}
  end

  defp apply_operation_message(state, %{code: code, message: msg}) do
    phase =
      case code do
        5011 -> :completed
        5012 -> :error
        5013 -> :error
        5014 -> :error
        _ -> state.operation.phase
      end

    errors = if phase == :error, do: [msg | state.errors], else: state.errors
    operation = %{state.operation | phase: phase}

    %{state | operation: operation, errors: errors}
  end
end
