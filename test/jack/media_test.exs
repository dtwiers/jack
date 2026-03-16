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
        titles: %{}
      }

      scope = user_scope_fixture()

      assert {:ok, %Rip{} = rip} = Media.create_rip(scope, valid_attrs)
      assert rip.status == :pending
      assert rip.disc_name == "some disc_name"
      assert rip.output_path == "some output_path"
      assert rip.drive_index == 42
      assert rip.titles == %{}
      assert rip.user_id == scope.user.id
    end

    test "create_rip/2 with invalid data returns error changeset" do
      scope = user_scope_fixture()
      assert {:error, %Ecto.Changeset{}} = Media.create_rip(scope, @invalid_attrs)
    end

    test "update_rip/3 with valid data updates the rip" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope)

      update_attrs = %{
        status: :ripping,
        disc_name: "some updated disc_name",
        output_path: "some updated output_path",
        drive_index: 43,
        titles: %{}
      }

      assert {:ok, %Rip{} = rip} = Media.update_rip(scope, rip, update_attrs)
      assert rip.status == :ripping
      assert rip.disc_name == "some updated disc_name"
      assert rip.output_path == "some updated output_path"
      assert rip.drive_index == 43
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
    end

    test "update_rip_status/2 returns error for non-existent rip" do
      assert {:error, :not_found} = Media.update_rip_status(999_999, :ripping)
    end
  end
end
