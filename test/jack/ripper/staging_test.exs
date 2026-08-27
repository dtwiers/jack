defmodule Jack.Ripper.StagingTest do
  use ExUnit.Case, async: false

  alias Jack.Ripper.Staging
  alias Jack.TestSupport.ApplicationEnv

  setup do
    root = Path.join(System.tmp_dir!(), "jack-staging-#{System.unique_integer([:positive])}")

    sibling =
      Path.join(System.tmp_dir!(), "jack-staging-sibling-#{System.unique_integer([:positive])}")

    File.mkdir_p!(root)
    File.mkdir_p!(sibling)
    File.write!(Path.join(sibling, "keep.txt"), "keep")
    ApplicationEnv.put(:jack, :rip, staging_root: root)

    on_exit(fn ->
      File.rm_rf(root)
      File.rm_rf(sibling)
    end)

    %{root: root, sibling: sibling}
  end

  test "creates and removes only the requested contained rip tree", %{
    root: root,
    sibling: sibling
  } do
    assert {:ok, attempt_directory} = Staging.prepare_attempt(12, 1)
    assert attempt_directory == Path.join([root, "rip-12", "attempt-1"])

    file_path = Path.join(attempt_directory, "movie.mkv")
    File.write!(file_path, "output")

    assert :ok = Staging.valid_file?(12, file_path)
    assert :ok = Staging.delete_rip_tree(12)
    refute File.exists?(Path.join(root, "rip-12"))
    assert File.exists?(Path.join(sibling, "keep.txt"))
  end

  test "rejects a symlinked rip tree", %{root: root, sibling: sibling} do
    File.ln_s!(sibling, Path.join(root, "rip-33"))

    assert {:error, :symlink_not_allowed} = Staging.delete_rip_tree(33)
    assert File.exists?(Path.join(sibling, "keep.txt"))
  end

  test "rejects a symlinked attempt directory", %{root: root, sibling: sibling} do
    rip_root = Path.join(root, "rip-33")
    attempt_directory = Path.join(rip_root, "attempt-1")
    File.mkdir_p!(rip_root)
    File.ln_s!(sibling, attempt_directory)

    assert {:error, :symlink_not_allowed} =
             Staging.validate_attempt_directory(33, attempt_directory)

    assert File.exists?(Path.join(sibling, "keep.txt"))
  end

  test "rejects a relative configured root" do
    ApplicationEnv.put(:jack, :rip, staging_root: "relative-root")

    assert {:error, :invalid_staging_root} = Staging.prepare_attempt(1, 1)
  end

  test "creates a missing configured root" do
    missing_root =
      Path.join(System.tmp_dir!(), "jack-missing-root-#{System.unique_integer([:positive])}")

    ApplicationEnv.put(:jack, :rip, staging_root: missing_root)

    assert :ok = Staging.ensure_root()
    assert File.dir?(missing_root)
  end

  test "rejects a symlinked configured root", %{root: root, sibling: sibling} do
    linked_root = Path.join(root, "linked-root")
    File.mkdir_p!(Path.join(sibling, "rip-9"))
    File.write!(Path.join([sibling, "rip-9", "movie.mkv"]), "output")
    File.ln_s!(sibling, linked_root)
    ApplicationEnv.put(:jack, :rip, staging_root: linked_root)

    assert {:error, :symlink_not_allowed} =
             Staging.valid_file?(9, Path.join([linked_root, "rip-9", "movie.mkv"]))
  end
end
