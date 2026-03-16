defmodule Jack.Makemkvcon.JobTest do
  use Jack.DataCase, async: true

  alias Jack.Makemkvcon.Job

  describe "schedule_info/1" do
    test "schedules an info job" do
      {:ok, job} = Job.schedule_info(drive: 0)

      assert job.args[:operation] == :info
      assert job.args[:drive] == 0
    end

    test "schedules an info job with default drive" do
      {:ok, job} = Job.schedule_info()

      assert job.args[:operation] == :info
      assert job.args[:drive] == 0
    end

    test "schedules with delay" do
      {:ok, job} = Job.schedule_info(in: 60)

      assert job.scheduled_at != nil
    end
  end

  describe "schedule_rip/4" do
    test "schedules a rip job with list of titles" do
      {:ok, job} = Job.schedule_rip(0, [1, 2, 3], "/output/path")

      assert job.args[:operation] == :mkv
      assert job.args[:drive] == 0
      assert job.args[:titles] == "1,2,3"
      assert job.args[:output_dir] == "/output/path"
    end

    test "schedules a rip job with single title" do
      {:ok, job} = Job.schedule_rip(0, "all", "/output/path")

      assert job.args[:operation] == :mkv
      assert job.args[:titles] == "all"
    end
  end

  describe "schedule_backup/3" do
    test "schedules a backup job" do
      {:ok, job} = Job.schedule_backup(0, "/output/path")

      assert job.args[:operation] == :backup
      assert job.args[:drive] == 0
      assert job.args[:output_dir] == "/output/path"
      assert job.args[:decrypt] == false
    end

    test "schedules a backup job with decrypt option" do
      {:ok, job} = Job.schedule_backup(0, "/output/path", decrypt: true)

      assert job.args[:decrypt] == true
    end
  end
end
