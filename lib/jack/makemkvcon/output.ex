defmodule Jack.Makemkvcon.Output do
  alias Jack.Makemkvcon.Messages.CurrentProgressTitle
  alias Jack.Makemkvcon.Messages.DiscInfoOutputMessage
  alias Jack.Makemkvcon.Messages.DiscInformation
  alias Jack.Makemkvcon.Messages.DriveScanMessage
  alias Jack.Makemkvcon.Messages.Message
  alias Jack.Makemkvcon.Messages.ProgressBarValues
  alias Jack.Makemkvcon.Messages.StreamInformation
  alias Jack.Makemkvcon.Messages.TitleInformation
  alias Jack.Makemkvcon.Messages.TotalProgressTitle

  NimbleCSV.define(MakemkvconParser, separator: ",", escape: "\"")

  def parse_output_log(output) do
    output
    |> String.split("\n")
    |> Enum.flat_map(&MakemkvconParser.parse_string(&1, skip_headers: false))
    |> Enum.map(fn parts ->
      CurrentProgressTitle.maybe_new(parts) ||
        DiscInfoOutputMessage.maybe_new(parts) ||
        DiscInformation.maybe_new(parts) ||
        DriveScanMessage.maybe_new(parts) ||
        Message.maybe_new(parts) ||
        ProgressBarValues.maybe_new(parts) ||
        StreamInformation.maybe_new(parts) ||
        TitleInformation.maybe_new(parts) ||
        TotalProgressTitle.maybe_new(parts) ||
        parts
    end)
  end
end
