defmodule Jack.MediaFixtures do
  @moduledoc """
  This module defines test helpers for creating
  entities via the `Jack.Media` context.
  """

  @doc """
  Generate a rip.
  """
  def rip_fixture(scope, attrs \\ %{}) do
    attrs =
      Enum.into(attrs, %{
        disc_name: "some disc_name",
        drive_index: 42,
        output_path: "some output_path",
        status: :pending,
        titles: %{}
      })

    {:ok, rip} = Jack.Media.create_rip(scope, attrs)
    rip
  end
end
