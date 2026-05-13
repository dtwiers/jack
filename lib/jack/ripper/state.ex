defmodule Jack.Ripper.State do
  @moduledoc false
  defmodule Drive do
    @moduledoc false

    @type status :: :empty | :open | :closed | :loading | :not_attached

    use TypedStruct

    typedstruct enforce: true do
      field :index, non_neg_integer()
      field :status, status()
      field :device_name, String.t(), enforce: false
      field :drive_name, String.t(), enforce: false
      field :disc, Disc.t(), enforce: false
      field :operation, RipOperation.t() | InfoOperation.t(), enforce: false
    end
  end

  defmodule Disc do
    @moduledoc false

    use TypedStruct

    @type disc_type :: :cd | :dvd | :blu_ray

    typedstruct do
      field :disc_type, disc_type()
      field :name, String.t()
      field :volume_name, String.t()
      field :language_code, String.t()
      field :language_name, String.t()
      field :attributes, %{non_neg_integer() => String.t()}, default: %{}
      field :titles, %{non_neg_integer() => Title.t()}, default: %{}
    end

    def get_resolutions(title) do
      title.streams
      |> Enum.filter(fn stream ->
        resolution = Map.get(stream.attributes, :resolution)
        is_binary(resolution) and Enum.count(String.split(resolution, "x")) == 2
      end)
      |> Enum.map(& &1.attributes.resolution)
      |> Enum.map(fn res ->
        [resx_string, resy_string] = String.split(res, "x")
        {resx, _} = Integer.parse(resx_string)
        {resy, _} = Integer.parse(resy_string)
        {resx, resy}
      end)
    end
  end

  defmodule Title do
    @moduledoc false

    use TypedStruct

    typedstruct do
      field :index, non_neg_integer(), enforce: true
      field :name, String.t()
      field :duration, String.t()
      field :size_bytes, non_neg_integer()
      field :source_file, String.t()
      field :output_filename, String.t()
      field :segment_map, String.t()
      field :language_code, String.t()
      field :language_name, String.t()
      field :description, String.t()
      field :attributes, %{non_neg_integer() => String.t()}, default: %{}
      field :streams, [Stream.t()], default: []
    end
  end

  defmodule Stream do
    @moduledoc false

    use TypedStruct

    @type track_type :: :video | :audio | :subtitles | atom()

    typedstruct do
      field :stream_index, non_neg_integer(), enforce: true
      field :track_type, track_type()
      field :codec_id, String.t()
      field :codec_name, String.t()
      field :codec_description, String.t()
      field :language_code, String.t()
      field :language_name, String.t()
      field :description, String.t()
      field :attributes, %{non_neg_integer() => String.t()}, default: %{}
    end
  end

  defmodule InfoOperation do
    @moduledoc false

    use TypedStruct

    typedstruct do
      field :progress, Progress.t()
    end
  end

  defmodule RipOperation do
    @moduledoc false

    use TypedStruct

    typedstruct do
      field :progress, Progress.t()
    end
  end

  defmodule Progress do
    @moduledoc false

    use TypedStruct

    typedstruct do
      field :total_progress, non_neg_integer()
      field :current_progress, non_neg_integer()
      field :max, non_neg_integer()
      field :overall_task, String.t()
      field :current_task, String.t()
    end
  end

  defmodule SystemScan do
    @moduledoc false

    alias Jack.Ripper.State.Drive

    use TypedStruct

    typedstruct do
      field :progress, Progress.t(), default: %Progress{}
      field :drives, [Drive.t()], default: []
      field :messages, [map()], default: []
      field :errors, [String.t()], default: []

      field :status, :not_started | :in_progress | :success | :error | :cancelled,
        default: :not_started
    end

    def add_drive(%Drive{} = drive, state) do
      %{state | system: %{state.system | drives: [drive | state.system.drives]}}
    end
  end

  use TypedStruct

  typedstruct enforce: true do
    field :system, SystemScan.t()
  end

  def new do
    %__MODULE__{
      system: %SystemScan{}
    }
  end

  def get_drive_by_index(%__MODULE__{} = state, drive_index) do
    Enum.find(state.system.drives, &(&1.index == drive_index))
  end

  def update_drive_by_index(%__MODULE__{} = state, drive_index, update_fun)
      when is_function(update_fun, 1) do
    case Enum.find_index(state.system.drives, &(&1.index == drive_index)) do
      nil -> raise "drive #{drive_index} was not found in state"
      index -> put_in(state.system.drives, List.update_at(state.system.drives, index, update_fun))
    end
  end

  alias Jack.Ripper.StateReducer

  def reduce(message, state, opts \\ []) do
    StateReducer.apply(message, state, opts)
  end
end
