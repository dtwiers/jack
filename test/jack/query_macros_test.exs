defmodule Jack.QueryMacrosTest do
  use Jack.DataCase, async: true
  import Jack.QueryMacros
  import Jack.AccountsFixtures
  import Jack.MediaFixtures
  alias Ecto.Adapters.SQL
  alias Jack.Media.Rip
  alias Jack.Repo

  test "sql_date_tz/2 results in correct query" do
    [rip] = create_rips(1)

    returned_rip =
      from(r in Rip,
        select: %{
          id: r.id,
          inserted_at_est: sql_date_tz(r.inserted_at, "America/New_York"),
          inserted_at_pst: sql_date_tz(r.inserted_at, "America/Los_Angeles")
        },
        limit: 1
      )
      |> Repo.one()

    utc_naive = DateTime.to_naive(rip.inserted_at)

    assert NaiveDateTime.compare(returned_rip.inserted_at_est, utc_naive) == :lt
    assert NaiveDateTime.compare(returned_rip.inserted_at_pst, utc_naive) == :lt

    assert NaiveDateTime.compare(returned_rip.inserted_at_pst, returned_rip.inserted_at_est) ==
             :lt
  end

  test "sql_is_distinct_from/2 results in correct query" do
    [rip] = create_rips(1)
    fake_id = rip.id + 1

    result =
      from(r in Rip,
        select: [
          sql_is_distinct_from(r.id, nil),
          sql_is_distinct_from(nil, r.id),
          sql_is_distinct_from(nil, nil),
          sql_is_distinct_from(r.id, r.id),
          sql_is_distinct_from(r.id, ^fake_id)
        ],
        limit: 1
      )
      |> Repo.one()

    assert result == [true, true, false, false, true]
  end

  test "sql_concat/1 results in correct query" do
    [rip] = create_rips(1)
    pinnable_value = "foo"

    # try concatenation
    result =
      from(r in Rip,
        select: sql_concat(r.id <> " literal " <> r.disc_name <> ^pinnable_value),
        limit: 1
      )
      |> Repo.one()

    assert result == "#{rip.id} literal #{rip.disc_name}foo"

    # try interpolation
    result =
      from(r in Rip,
        select: sql_concat("#{r.id} literal #{r.disc_name} #{^pinnable_value}"),
        limit: 1
      )
      |> Repo.one()

    assert result == "#{rip.id} literal #{rip.disc_name} foo"

    # try interpolation and concatenation
    result =
      from(r in Rip,
        select: sql_concat("#{r.id} literal " <> r.disc_name <> ^pinnable_value),
        limit: 1
      )
      |> Repo.one()

    assert result == "#{rip.id} literal #{rip.disc_name}foo"
    # try just a plain list
    result =
      from(r in Rip,
        select: sql_concat([r.id, " literal ", r.disc_name, ^pinnable_value]),
        limit: 1
      )
      |> Repo.one()

    assert result == "#{rip.id} literal #{rip.disc_name}foo"
  end

  test "sql_concat/1 generates the right SQL" do
    pinnable_value = "foo"
    # try concatenation
    {sql, args} =
      SQL.to_sql(
        :all,
        Repo,
        from(r in Rip,
          select: sql_concat(r.id <> " literal " <> r.disc_name <> ^pinnable_value),
          limit: 1
        )
      )

    assert sql ==
             ~s[SELECT concat(r0."id"::text, ' literal ', r0."disc_name"::text, $1::text) FROM "rips" AS r0 LIMIT 1]

    assert args == [pinnable_value]

    # try interpolation
    {sql, args} =
      SQL.to_sql(
        :all,
        Repo,
        from(r in Rip,
          select: sql_concat("#{r.id} literal #{r.disc_name} #{^pinnable_value}"),
          limit: 1
        )
      )

    assert sql ==
             ~s[SELECT concat(r0."id"::text, ' literal ', r0."disc_name"::text, ' ', $1::text) FROM "rips" AS r0 LIMIT 1]

    assert args == [pinnable_value]

    # try interpolation and concatenation
    {sql, args} =
      SQL.to_sql(
        :all,
        Repo,
        from(r in Rip,
          select: sql_concat("#{r.id} literal " <> r.disc_name <> ^pinnable_value),
          limit: 1
        )
      )

    assert sql ==
             ~s[SELECT concat(r0."id"::text, ' literal ', r0."disc_name"::text, $1::text) FROM "rips" AS r0 LIMIT 1]

    assert args == [pinnable_value]

    # try just a plain list
    {sql, args} =
      SQL.to_sql(
        :all,
        Repo,
        from(r in Rip,
          select: sql_concat([r.id, " literal ", r.disc_name, ^pinnable_value]),
          limit: 1
        )
      )

    assert sql ==
             ~s[SELECT concat(r0."id"::text, ' literal ', r0."disc_name"::text, $1::text) FROM "rips" AS r0 LIMIT 1]

    assert args == [pinnable_value]
  end

  test "sql_cond/1 results in correct query" do
    [rip1, rip2, rip3, rip4] = create_rips(4)
    rip1 |> Ecto.Changeset.change(%{disc_name: "config_audit"}) |> Repo.update!()
    rip2 |> Ecto.Changeset.change(%{disc_name: "retry_sync"}) |> Repo.update!()
    rip3 |> Ecto.Changeset.change(%{disc_name: "discussions_sync"}) |> Repo.update!()
    rip4 |> Ecto.Changeset.change(%{disc_name: "claim_updates"}) |> Repo.update!()

    result =
      from(r in Rip,
        select: %{
          rip_category:
            sql_cond do
              ilike(r.disc_name, ^"%audit%") -> ^"Audit"
              ilike(r.disc_name, ^"%sync%") -> sql_concat("Sync (#{r.disc_name})")
              true -> ^"Other"
            end,
          disc_name: r.disc_name
        },
        order_by: [r.disc_name]
      )
      |> Repo.all()

    assert result == [
             %{rip_category: "Other", disc_name: "claim_updates"},
             %{rip_category: "Audit", disc_name: "config_audit"},
             %{rip_category: "Sync (discussions_sync)", disc_name: "discussions_sync"},
             %{rip_category: "Sync (retry_sync)", disc_name: "retry_sync"}
           ]
  end

  test "sql_cond/1 generates the right SQL" do
    {sql, args} =
      SQL.to_sql(
        :all,
        Repo,
        from(r in Rip,
          select: %{
            rip_category:
              sql_cond do
                ilike(r.disc_name, ^"%audit%") -> ^"Audit"
                ilike(r.disc_name, ^"%sync%") -> sql_concat("Sync (#{r.disc_name})")
                true -> ^"Other"
              end,
            id: r.id
          }
        )
      )

    assert sql ==
             ~s[SELECT CASE WHEN r0."disc_name" ILIKE $1 THEN $2 WHEN r0."disc_name" ILIKE $3 THEN concat('Sync (', r0."disc_name"::text, ')') ELSE $4 END, r0."id" FROM "rips" AS r0]

    assert args == ["%audit%", "Audit", "%sync%", "Other"]
  end

  test "sql_case/2 results in correct query" do
    [rip1, rip2, rip3, rip4] = create_rips(4)
    rip1 |> Ecto.Changeset.change(%{disc_name: "scheduled"}) |> Repo.update!()
    rip2 |> Ecto.Changeset.change(%{disc_name: "paid"}) |> Repo.update!()
    rip3 |> Ecto.Changeset.change(%{disc_name: "accepted"}) |> Repo.update!()
    rip4 |> Ecto.Changeset.change(%{disc_name: "other"}) |> Repo.update!()

    result =
      from(r in Rip,
        select: %{
          rip_category:
            sql_case r.disc_name do
              "scheduled" -> "Scheduled"
              "paid" -> sql_concat("Paid (#{r.disc_name})")
              "accepted" -> "Accepted"
              _ -> "Other"
            end,
          unmatched_category:
            sql_case r.disc_name do
              "scheduled" -> "Scheduled"
              "paid" -> "Paid"
            end,
          disc_name: r.disc_name
        },
        order_by: [r.disc_name]
      )
      |> Repo.all()

    assert result == [
             %{rip_category: "Accepted", unmatched_category: nil, disc_name: "accepted"},
             %{rip_category: "Other", unmatched_category: nil, disc_name: "other"},
             %{rip_category: "Paid (paid)", unmatched_category: "Paid", disc_name: "paid"},
             %{rip_category: "Scheduled", unmatched_category: "Scheduled", disc_name: "scheduled"}
           ]
  end

  test "sql_case/2 generates the right SQL" do
    {sql, args} =
      SQL.to_sql(
        :all,
        Repo,
        from(r in Rip,
          select: %{
            rip_category:
              sql_case r.disc_name do
                "scheduled" -> "Scheduled"
                "paid" -> sql_concat("Paid (#{r.disc_name})")
                _ -> "Other"
              end,
            id: r.id
          }
        )
      )

    assert sql ==
             ~s[SELECT CASE r0."disc_name" WHEN 'scheduled' THEN 'Scheduled' WHEN 'paid' THEN concat('Paid (', r0."disc_name"::text, ')') ELSE 'Other' END, r0."id" FROM "rips" AS r0]

    assert args == []
  end

  test "sql_string_agg/3 generates the right SQL" do
    delimiter = "|"

    {sql, args} =
      SQL.to_sql(
        :all,
        Repo,
        from(r in Rip,
          select:
            sql_string_agg(r.disc_name, ^delimiter,
              distinct: true,
              order_by: [asc: r.id, desc: r.disc_name],
              filter: [where: not is_nil(r.disc_name)]
            )
        )
      )

    assert sql ==
             ~s[SELECT string_agg(DISTINCT r0."disc_name"::text, $1 ORDER BY r0."id" ASC, r0."disc_name" DESC) FILTER (WHERE NOT (r0."disc_name" IS NULL)) FROM "rips" AS r0]

    assert args == [delimiter]
  end

  test "sql_string_agg supports 1- and 2-argument forms" do
    {sql, args} =
      SQL.to_sql(
        :all,
        Repo,
        from(r in Rip,
          select: [
            sql_string_agg(r.disc_name),
            sql_string_agg(r.disc_name, order_by: [asc: r.id]),
            sql_string_agg(r.disc_name, "|")
          ]
        )
      )

    assert sql ==
             ~s[SELECT string_agg(r0."disc_name"::text, ', '), string_agg(r0."disc_name"::text, ', ' ORDER BY r0."id" ASC), string_agg(r0."disc_name"::text, '|') FROM "rips" AS r0]

    assert args == []
  end

  test "sql_jsonb_agg/2 generates the right SQL" do
    {sql, args} =
      SQL.to_sql(
        :all,
        Repo,
        from(r in Rip,
          select:
            sql_jsonb_agg(
              sql_jsonb_build_object(%{"id" => r.id, "name" => r.disc_name}),
              distinct: true,
              order_by: [asc: r.id, desc: r.disc_name],
              filter: [where: r.id > 0]
            )
        )
      )

    assert sql ==
             ~s[SELECT jsonb_agg(DISTINCT jsonb_build_object('id', r0."id", 'name', r0."disc_name") ORDER BY r0."id" ASC, r0."disc_name" DESC) FILTER (WHERE r0."id" > 0) FROM "rips" AS r0]

    assert args == []
  end

  test "sql_array_agg/2 generates the right SQL" do
    {sql, args} =
      SQL.to_sql(
        :all,
        Repo,
        from(r in Rip,
          select:
            sql_array_agg(r.id,
              distinct: true,
              order_by: [desc_nulls_last: r.inserted_at],
              filter: [where: r.id > 0]
            )
        )
      )

    assert sql ==
             ~s[SELECT array_agg(DISTINCT r0."id" ORDER BY r0."inserted_at" DESC NULLS LAST) FILTER (WHERE r0."id" > 0) FROM "rips" AS r0]

    assert args == []
  end

  test "sql_filter/2 generates the right SQL when piped from aggregate" do
    {sql, args} =
      SQL.to_sql(
        :all,
        Repo,
        from(r in Rip,
          select:
            sql_jsonb_agg(
              sql_jsonb_build_object(%{foo: r.id}),
              order_by: [asc: r.id, desc: r.disc_name]
            )
            |> sql_filter(where: r.id == 123)
        )
      )

    assert sql ==
             ~s[SELECT jsonb_agg(jsonb_build_object('foo', r0."id") ORDER BY r0."id" ASC, r0."disc_name" DESC) FILTER (WHERE r0."id" = 123) FROM "rips" AS r0]

    assert args == []
  end

  test "sql_jsonb_build_object/1 generates the right SQL for map and pair forms" do
    {map_sql, map_args} =
      SQL.to_sql(
        :all,
        Repo,
        from(r in Rip,
          select:
            sql_jsonb_build_object(%{
              "id" => r.id,
              :disc_name => r.disc_name,
              r.id => r.title_snapshot
            })
        )
      )

    assert map_sql ==
             ~s[SELECT jsonb_build_object('id', r0."id", 'disc_name', r0."disc_name", r0."id", r0."title_snapshot") FROM "rips" AS r0]

    assert map_args == []

    {pair_sql, pair_args} =
      SQL.to_sql(
        :all,
        Repo,
        from(r in Rip,
          select: sql_jsonb_build_object([{"id", r.id}, {r.disc_name, r.title_snapshot}])
        )
      )

    assert pair_sql ==
             ~s[SELECT jsonb_build_object('id', r0."id", r0."disc_name", r0."title_snapshot") FROM "rips" AS r0]

    assert pair_args == []
  end

  test "sql_nullif/2 generates the right SQL for literal and parameterized comparands" do
    other_name = "other"

    {sql, args} =
      SQL.to_sql(
        :all,
        Repo,
        from(r in Rip,
          select: [
            sql_nullif(r.disc_name, "integration_test"),
            sql_nullif(r.id, 0),
            sql_nullif(r.disc_name, ^other_name)
          ],
          limit: 1
        )
      )

    assert sql ==
             ~s[SELECT NULLIF(r0."disc_name", 'integration_test'), NULLIF(r0."id", 0), NULLIF(r0."disc_name", $1) FROM "rips" AS r0 LIMIT 1]

    assert args == [other_name]
  end

  defp create_rips(count) do
    scope = user_scope_fixture()

    Enum.map(1..count, fn x ->
      rip_fixture(scope, %{disc_name: "integration_test", titles: %{id: x}})
    end)
  end
end
