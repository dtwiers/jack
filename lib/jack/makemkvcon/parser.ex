defmodule Jack.Makemkvcon.Parser do
  @moduledoc """
  Parser for makemkvcon output messages.
  Uses pattern matching to dispatch to specific message parsers.
  """

  NimbleCSV.define(MakemkvconParser, separator: ",", escape: "\"")

  alias Jack.Makemkvcon.Messages.{
    CurrentProgressTitle,
    DiscInfoOutputMessage,
    DiscInformation,
    DriveScanMessage,
    Message,
    ProgressBarValues,
    StreamInformation,
    TitleInformation,
    TotalProgressTitle
  }

  @doc """
  Parse a single line of makemkvcon output.
  Returns a struct or nil for unparseable/empty lines.
  """
  def parse_line(line) do
    line
    |> String.trim()
    |> case do
      "" ->
        nil

      trimmed ->
        case MakemkvconParser.parse_string(trimmed, skip_headers: false) do
          [parts] -> parse_message(parts)
          _ -> nil
        end
    end
  rescue
    NimbleCSV.ParseError -> nil
  end

  defp parse_message([]), do: nil
  defp parse_message(["DRV:" <> _ | _] = parts), do: parse_drive(parts)
  defp parse_message(["MSG:" <> _ | _] = parts), do: parse_msg(parts)
  defp parse_message(["TCOUNT:" <> _ | _] = parts), do: parse_tcount(parts)
  defp parse_message(["CINFO:" <> _ | _] = parts), do: parse_cinfo(parts)
  defp parse_message(["TINFO:" <> _ | _] = parts), do: parse_tinfo(parts)
  defp parse_message(["SINFO:" <> _ | _] = parts), do: parse_sinfo(parts)
  defp parse_message(["PRGT:" <> _ | _] = parts), do: parse_prgt(parts)
  defp parse_message(["PRGC:" <> _ | _] = parts), do: parse_prgc(parts)
  defp parse_message(["PRGV:" <> _ | _] = parts), do: parse_prgv(parts)
  defp parse_message(parts), do: {:unknown, parts}

  defp parse_drive(["DRV:" <> index, status, _enabled, flags, drive_name, disc_name | rest]) do
    device_name = List.first(rest) || ""

    %DriveScanMessage{
      index: String.to_integer(index),
      status: parse_drive_status(status),
      flags: String.to_integer(flags),
      disc_type: parse_disc_type(flags),
      drive_name: drive_name,
      disc_name: disc_name,
      device_name: device_name
    }
  end

  defp parse_drive_status(status) do
    case String.to_integer(status) do
      0 -> :empty
      1 -> :open
      2 -> :closed
      3 -> :loading
      _ -> :not_attached
    end
  end

  defp parse_disc_type(flags) do
    case String.to_integer(flags) do
      0 -> :unknown
      1 -> :dvd
      12 -> :blu_ray
      28 -> :blu_ray
      _ -> :unknown
    end
  end

  defp parse_msg(["MSG:" <> code, flags, count, message, format | params]) do
    %Message{
      code: String.to_integer(code),
      flags: String.to_integer(flags),
      count: String.to_integer(count),
      message: message,
      format: format,
      params: params
    }
  end

  defp parse_tcount(["TCOUNT:" <> count]) do
    %DiscInfoOutputMessage{count: String.to_integer(count)}
  end

  defp parse_cinfo(["CINFO:" <> id, code, value]) do
    %DiscInformation{
      id: String.to_integer(id),
      code: String.to_integer(code),
      value: value
    }
  end

  defp parse_tinfo(["TINFO:" <> title, id, code, value]) do
    %TitleInformation{
      title: String.to_integer(title),
      id: String.to_integer(id),
      code: String.to_integer(code),
      value: value
    }
  end

  defp parse_sinfo(["SINFO:" <> title_index, stream_index, id, code, value]) do
    %StreamInformation{
      title_index: String.to_integer(title_index),
      stream_index: String.to_integer(stream_index),
      id: String.to_integer(id),
      code: String.to_integer(code),
      value: value
    }
  end

  defp parse_prgt(["PRGT:" <> code, id, name]) do
    %TotalProgressTitle{
      code: String.to_integer(code),
      id: String.to_integer(id),
      name: name
    }
  end

  defp parse_prgc(["PRGC:" <> code, id, name]) do
    %CurrentProgressTitle{
      code: String.to_integer(code),
      id: String.to_integer(id),
      name: name
    }
  end

  defp parse_prgv(["PRGV:" <> current, total, max]) do
    max_val = String.to_integer(max)
    current_val = String.to_integer(current)
    total_val = String.to_integer(total)

    %ProgressBarValues{
      current: current_val,
      total: total_val,
      max: max_val,
      normalized_current: current_val / max_val,
      normalized_total: total_val / max_val
    }
  end

  @doc """
  Parse all lines from output into a list of messages.
  Includes {:unknown, parts} for unrecognized lines.
  """
  def parse_output(output) when is_binary(output) do
    output
    |> String.split("\n")
    |> Enum.map(&parse_line/1)
    |> Enum.filter(& &1)
  end
end
