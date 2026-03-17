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

  describe "build_args" do
    test ":scan builds args for listing all drives" do
      args = Runner.build_args(:scan)
      assert "-r" in args
      assert "info" in args
      assert "disc:9999" in args
    end

    test ":info builds args for specific drive" do
      args = Runner.build_args(:info, 0)
      assert "-r" in args
      assert "--noscan" in args
      assert "--message=-stdout" in args
      assert "--progress=-stdout" in args
      assert "info" in args
      assert "disc:0" in args
    end

    test ":mkv builds args for ripping" do
      args = Runner.build_args(:mkv, drive_number: 0, titles: "1", output: "/tmp/out")
      assert "-r" in args
      assert "--noscan" in args
      assert "--message=-stdout" in args
      assert "--progress=-stdout" in args
      assert "mkv" in args
      assert "disc:0" in args
      assert "1" in args
      assert "/tmp/out" in args
    end

    test ":backup builds args for disc backup" do
      args = Runner.build_args(:backup, drive_number: 0, output: "/tmp/backup")
      assert "-r" in args
      assert "backup" in args
      assert "disc:0" in args
      assert "/tmp/backup" in args
    end
  end
end
