defmodule Jack.MediaTest do
  use Jack.DataCase, async: true

  alias Jack.Media
  alias Jack.Media.Rip

  import Jack.AccountsFixtures, only: [user_scope_fixture: 0]
  import Jack.MediaFixtures

  describe "shared Rips" do
    test "creates a Rip with durable snapshots and immutable attribution" do
      scope = user_scope_fixture()

      attrs = %{
        disc_name: "Example Disc",
        title_name: "Main Feature",
        drive_index: 2,
        title_index: 0,
        status: :pending,
        disc_fingerprint: "a" <> String.duplicate("b", 63),
        disc_snapshot: %{"type" => "blu_ray", "name" => "Example Disc", "volume" => "EXAMPLE"},
        title_snapshot: %{
          "index" => 0,
          "source_file" => "00000.m2ts",
          "size_bytes" => 1,
          "duration" => "00:00:01",
          "segment_map" => ["00000.m2ts"]
        }
      }

      assert {:ok, %Rip{} = rip} = Media.create_rip(scope, attrs)
      assert rip.created_by_user_id == scope.user.id
      assert rip.status == :pending
      assert rip.title_snapshot == attrs.title_snapshot
    end

    test "makes rips visible to every authenticated user" do
      creator_scope = user_scope_fixture()
      other_scope = user_scope_fixture()
      rip = rip_fixture(creator_scope)

      assert Media.get_rip!(other_scope, rip.id).id == rip.id
      assert Enum.any?(Media.list_rips(other_scope), &(&1.id == rip.id))
    end

    test "broadcasts committed updates on the global topic" do
      creator_scope = user_scope_fixture()
      other_scope = user_scope_fixture()
      assert :ok = Media.subscribe_rips(creator_scope)
      assert :ok = Media.subscribe_rips(other_scope)

      assert {:ok, rip} = Media.create_rip(creator_scope, fixture_attrs())
      rip_id = rip.id
      assert_receive {:created, %Rip{id: ^rip_id}}
    end

    test "allows another authenticated user to lock identity without changing attribution" do
      creator_scope = user_scope_fixture()
      other_scope = user_scope_fixture()
      rip = rip_fixture(creator_scope)

      assert {:ok, updated} =
               Media.lock_rip_identity(other_scope, rip, %{
                 source: :imdb,
                 source_id: "tt1234567",
                 media_kind: :movie,
                 metadata: %{}
               })

      assert updated.created_by_user_id == creator_scope.user.id
      assert updated.identity_source_id == "tt1234567"
    end

    test "rejects deletion while a Rip is active" do
      scope = user_scope_fixture()
      rip = rip_fixture(scope)

      assert {:error, :active_rip} = Media.delete_rip(scope, rip)
      assert Media.get_rip!(scope, rip.id).id == rip.id
    end
  end

  defp fixture_attrs do
    %{
      disc_name: "Example Disc",
      title_name: "Main Feature",
      drive_index: 2,
      title_index: 0,
      status: :pending,
      disc_fingerprint: "fixture-#{System.unique_integer([:positive])}",
      disc_snapshot: %{"type" => "blu_ray", "name" => "Example Disc", "volume" => "EXAMPLE"},
      title_snapshot: %{
        "index" => 0,
        "source_file" => "00000.m2ts",
        "size_bytes" => 1,
        "duration" => "00:00:01",
        "segment_map" => ["00000.m2ts"]
      }
    }
  end
end
