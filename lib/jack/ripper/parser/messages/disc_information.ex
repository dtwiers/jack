defmodule Jack.Ripper.Parser.Messages.DiscInformation do
  @moduledoc "CINFO: disc information message."

  defstruct [:id, :code, :value]

  @type t :: %__MODULE__{
          id: non_neg_integer(),
          code: non_neg_integer(),
          value: String.t()
        }

  @spec new(map()) :: t()
  def new(%{id: id, code: code, value: value}) do
    %__MODULE__{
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

defimpl Jack.Ripper.StateReducer, for: Jack.Ripper.Parser.Messages.DiscInformation do
  alias Jack.Ripper.Parser.Messages.DiscInformation
  alias Jack.Ripper.State

  # Attribute ID mappings from apdefs.h
  @disc_attributes %{
    1 => :disc_type,
    2 => :name,
    28 => :language_code,
    29 => :language_name,
    30 => :disc_name_alt,
    31 => :source_info_html,
    32 => :volume_name,
    33 => :sequence_number
  }

  @impl true
  @doc """
  Updates disc information for the specified drive.

  Known attribute IDs are mapped to disc fields:
    - 1: disc_type (normalized to :cd, :dvd, or :blu_ray)
    - 2: name (disc name)
    - 28: language_code
    - 29: language_name
    - 30: disc_name_alt (stored in attributes map)
    - 31: source_info_html (stored in attributes map)
    - 32: volume_name
    - 33: sequence_number (stored in attributes map)

  Unknown attribute IDs are stored in the attributes map with their original ID.

  Required opts:
    - `:drive_index`: The index of the drive containing the disc.
  """
  def apply(%DiscInformation{id: id, value: value}, state, opts) do
    drive_index = opts[:drive_index] || raise "drive_index required for DiscInformation"

    case @disc_attributes[id] do
      nil ->
        {state, _} =
          get_and_update_in(
            state,
            [
              Access.key(:system),
              Access.key(:drives, []),
              Access.at(drive_index),
              Access.key(:disc, %State.Disc{attributes: %{}, titles: %{}}),
              Access.key(:attributes, %{})
            ],
            &Map.put(&1, id, value)
          )

        state

      :disc_type ->
        disc_type = normalize_disc_type(value)

        {state, _} =
          get_and_update_in(
            state,
            [
              Access.key(:system),
              Access.key(:drives, []),
              Access.at(drive_index),
              Access.key(:disc, %State.Disc{attributes: %{}, titles: %{}})
            ],
            &%{&1 | disc_type: disc_type}
          )

        state

      field when field in [:name, :language_code, :language_name, :volume_name] ->
        {state, _} =
          get_and_update_in(
            state,
            [
              Access.key(:system),
              Access.key(:drives, []),
              Access.at(drive_index),
              Access.key(:disc, %State.Disc{attributes: %{}, titles: %{}})
            ],
            &%{&1 | field => value}
          )

        state

      field when field in [:disc_name_alt, :source_info_html, :sequence_number] ->
        attr_key = Atom.to_string(field)

        {state, _} =
          get_and_update_in(
            state,
            [
              Access.key(:system),
              Access.key(:drives, []),
              Access.at(drive_index),
              Access.key(:disc, %State.Disc{attributes: %{}, titles: %{}}),
              Access.key(:attributes, %{})
            ],
            &Map.put(&1, attr_key, value)
          )

        state
    end
  end

  defp normalize_disc_type("Blu-ray disc"), do: :blu_ray
  defp normalize_disc_type("DVD disc"), do: :dvd
  defp normalize_disc_type("CD disc"), do: :cd
  defp normalize_disc_type(value), do: value
end
