defmodule JackWeb.RouterTest do
  use ExUnit.Case, async: true

  test "does not expose removed or development-only routes in test" do
    paths = Enum.map(JackWeb.Router.__routes__(), & &1.path)

    refute "/curate/identify" in paths
    refute "/show-and-tell" in paths
    refute "/dev/show-and-tell" in paths
  end
end
