defmodule Jack.MediaTest do
  use Jack.DataCase

  alias Jack.Media

  describe "rips" do
    alias Jack.Media.Rip

    import Jack.AccountsFixtures, only: [user_scope_fixture: 0]
    import Jack.MediaFixtures

    @invalid_attrs %{status: nil, disc_name: nil, output_path: nil, drive_index: nil, titles: nil}

    test "list_rips/1 returns all scoped rips" do
      scope = user_scope_fixture()
      other_scope = user_scope_fixture()
      rip = rip_fixture(scope)
      other_rip = rip_fixture(other_scope)
      assert Media.list_rips(scope) == [rip]
      assert Media.list_rips(other_scope) == [other_rip]
    end

    test "list_rips/1 returns newest first" do
      scope = user_scope_fixture()
      older = rip_fixture(scope, %{disc_name: "Older"})
      newer = rip_fixture(scope, %{disc_name: "Newer"})

      assert [first, second] = Media.list_rips(scope)
      assert first.id == newer.id
      assert second.id == older.id
    end

    test "get_rip!/2 returns the rip with given id" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope)
      other_scope = user_scope_fixture()
      assert Media.get_rip!(scope, rip.id) == rip
      assert_raise Ecto.NoResultsError, fn -> Media.get_rip!(other_scope, rip.id) end
    end

    test "create_rip/2 with valid data creates a rip" do
      valid_attrs = %{
        status: :pending,
        disc_name: "some disc_name",
        output_path: "some output_path",
        drive_index: 42,
        title_index: 0,
        title_name: "Main Feature",
        hdr: false,
        titles: %{}
      }

      scope = user_scope_fixture()

      assert {:ok, %Rip{} = rip} = Media.create_rip(scope, valid_attrs)
      assert rip.status == :pending
      assert rip.disc_name == "some disc_name"
      assert rip.output_path == "some output_path"
      assert rip.drive_index == 42
      assert rip.title_index == 0
      assert rip.title_name == "Main Feature"
      assert rip.titles == %{}
      assert rip.user_id == scope.user.id
    end

    test "create_rip/2 with invalid data returns error changeset" do
      scope = user_scope_fixture()
      assert {:error, %Ecto.Changeset{}} = Media.create_rip(scope, @invalid_attrs)
    end

    test "create_rips_for_titles/2 creates one record per title" do
      scope = user_scope_fixture()

      attrs_list = [
        %{
          disc_name: "Movie",
          title_name: "Title 1",
          output_path: "/tmp/t1",
          status: :pending,
          drive_index: 1,
          title_index: 0,
          titles: %{selected: [0], count: 1}
        },
        %{
          disc_name: "Movie",
          title_name: "Title 2",
          output_path: "/tmp/t2",
          status: :pending,
          drive_index: 1,
          title_index: 1,
          titles: %{selected: [1], count: 1}
        }
      ]

      assert {:ok, rips} = Media.create_rips_for_titles(scope, attrs_list)
      assert Enum.map(rips, & &1.title_index) == [0, 1]
    end

    test "update_rip/3 with valid data updates the rip" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope)

      update_attrs = %{
        status: :ripping,
        disc_name: "some updated disc_name",
        output_path: "some updated output_path",
        drive_index: 43,
        hdr: true,
        titles: %{}
      }

      assert {:ok, %Rip{} = rip} = Media.update_rip(scope, rip, update_attrs)
      assert rip.status == :ripping
      assert rip.disc_name == "some updated disc_name"
      assert rip.output_path == "some updated output_path"
      assert rip.drive_index == 43
      assert rip.hdr == true
      assert rip.titles == %{}
    end

    test "update_rip/3 with invalid scope raises" do
      scope = user_scope_fixture()
      other_scope = user_scope_fixture()
      rip = rip_fixture(scope)

      assert_raise MatchError, fn ->
        Media.update_rip(other_scope, rip, %{})
      end
    end

    test "update_rip/3 with invalid data returns error changeset" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope)
      assert {:error, %Ecto.Changeset{}} = Media.update_rip(scope, rip, @invalid_attrs)
      assert rip == Media.get_rip!(scope, rip.id)
    end

    test "delete_rip/2 deletes the rip" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope)
      assert {:ok, %Rip{}} = Media.delete_rip(scope, rip)
      assert_raise Ecto.NoResultsError, fn -> Media.get_rip!(scope, rip.id) end
    end

    test "delete_rip/2 with invalid scope raises" do
      scope = user_scope_fixture()
      other_scope = user_scope_fixture()
      rip = rip_fixture(scope)
      assert_raise MatchError, fn -> Media.delete_rip(other_scope, rip) end
    end

    test "change_rip/2 returns a rip changeset" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope)
      assert %Ecto.Changeset{} = Media.change_rip(scope, rip)
    end

    test "update_rip_status/2 updates the status" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope)

      assert {:ok, updated} = Media.update_rip_status(rip.id, :ripping)
      assert updated.status == :ripping
      assert %DateTime{} = updated.started_at
    end

    test "update_rip_status/2 stores completion timestamps and runtime" do
      scope = user_scope_fixture()
      started_at = DateTime.add(DateTime.utc_now(:second), -125, :second)
      rip = rip_fixture(scope, %{started_at: started_at, status: :ripping})

      assert {:ok, updated} = Media.update_rip_status(rip.id, :completed)
      assert updated.status == :completed
      assert %DateTime{} = updated.finished_at
      assert updated.runtime_seconds >= 125
    end

    test "update_rip_media_details/2 updates rip media metadata" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope)

      attrs = %{
        encoding: "hevc",
        bit_depth: 10,
        hdr: true,
        resolution: "3840x2160",
        file_path: "/tmp/movie.mkv"
      }

      assert {:ok, updated} = Media.update_rip_media_details(rip.id, attrs)
      assert updated.encoding == "hevc"
      assert updated.bit_depth == 10
      assert updated.hdr == true
      assert updated.resolution == "3840x2160"
      assert updated.file_path == "/tmp/movie.mkv"
    end

    test "update_rip_status/2 returns error for non-existent rip" do
      assert {:error, :not_found} = Media.update_rip_status(999_999, :ripping)
    end

    test "update_rip_media_details/2 returns error for non-existent rip" do
      assert {:error, :not_found} = Media.update_rip_media_details(999_999, %{})
    end

    test "delete_rip_with_files/2 deletes record when file is missing" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope, %{file_path: "/tmp/does_not_exist/movie.mkv", status: :completed})

      assert {:ok, deleted_rip} = Media.delete_rip_with_files(scope, rip)

      assert deleted_rip.id == rip.id
      assert_raise Ecto.NoResultsError, fn -> Media.get_rip!(scope, rip.id) end
    end
  end
end
