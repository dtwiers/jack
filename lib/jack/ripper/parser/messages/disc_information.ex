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
        update_disc(state, drive_index, fn disc ->
          %{disc | attributes: Map.put(disc.attributes, id, value)}
        end)

      :disc_type ->
        disc_type = normalize_disc_type(value)

        update_disc(state, drive_index, &%{&1 | disc_type: disc_type})

      field when field in [:name, :language_code, :language_name, :volume_name] ->
        update_disc(state, drive_index, &%{&1 | field => value})

      field when field in [:disc_name_alt, :source_info_html, :sequence_number] ->
        update_disc(state, drive_index, fn disc ->
          %{disc | attributes: Map.put(disc.attributes, field, value)}
        end)
    end
  end

  defp update_disc(state, drive_index, update_fun) do
    State.update_drive_by_index(state, drive_index, fn drive ->
      disc = drive.disc || %State.Disc{attributes: %{}, titles: %{}}
      %{drive | disc: update_fun.(disc)}
    end)
  end

  defp normalize_disc_type("Blu-ray disc"), do: :blu_ray
  defp normalize_disc_type("DVD disc"), do: :dvd
  defp normalize_disc_type("CD disc"), do: :cd
  defp normalize_disc_type(value), do: value
end
