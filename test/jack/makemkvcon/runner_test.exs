defmodule Jack.Makemkvcon.RunnerTest do
  use Jack.DataCase, async: true

  alias Jack.Makemkvcon.Runner

  describe "Result struct" do
    test "creates result struct" do
      result = %Runner.Result{exit_code: 0, state: nil, output: "test"}

      assert result.exit_code == 0
      assert result.output == "test"
    end
  end
end
