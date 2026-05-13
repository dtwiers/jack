defmodule Jack.QueryMacros do
  import Ecto.Query, warn: false

  @moduledoc """
  Utility macros for working with Ecto queries.

  These macros return quoted AST that expands to `fragment(...)` calls,
  so they are meant to be used inside Ecto queries (`select`, `where`,
  `update`, etc.).

  Generally, only macros that generate really obvious, generic SQL should be written here, and generally with
  a sense of predictability, simplicity, and reusability - we should have no surprises here.
  """

  @doc """
  Convert a UTC timestamp to a given time zone, defaulting to `"America/Chicago"` if `nil` or resolves to `nil` (ecto query functions work here).

  Internally emits:

  ```sql
  (? AT TIME ZONE 'UTC' AT TIME ZONE coalesce(?, 'America/Chicago'))
  ````

  Useful when you store `timestamptz` in UTC and want a local `timestamptz` for formatting/logic.

  ## Examples

  ```
    import Ecto.Query
    import CB.QueryMacros

    # format `inserted_at` in a local zone
    from u in User,
      select: sql_to_char(sql_date_tz(u.inserted_at, ^"America/Los_Angeles"), ^"YYYY-MM-DD HH24:MI:SS")

    # fall back to America/Chicago when zone is nil
    from u in User,
      where: sql_date_tz(u.last_seen_at, ^nil) > type(^~U[2024-01-01 00:00:00Z], :utc_datetime)
  ```
  """
  @spec sql_date_tz(term(), term()) :: Macro.t()
  defmacro sql_date_tz(date, time_zone) do
    quote do
      fragment(
        "(? AT TIME ZONE 'UTC' AT TIME ZONE coalesce(?, 'America/Chicago'))",
        unquote(date),
        unquote(time_zone)
      )
    end
  end

  @doc """
  Wrap `to_char/2` for formatting values (dates, numbers) with a PostgreSQL format string.

  ## Examples

  ```
    import Ecto.Query
    import CB.QueryMacros

    from o in Order,
      select: sql_to_char(o.total_cents / 100.0, ^"FM9999990D00")

    from u in User,
      select: sql_to_char(u.inserted_at, ^"YYYY-MM-DD")
  ```

  """
  @spec sql_to_char(term(), term()) :: Macro.t()
  defmacro sql_to_char(value, format) do
    quote do
      fragment("to_char(?, ?)", unquote(value), unquote(format))
    end
  end

  @doc """
  PostgreSQL `IS DISTINCT FROM` comparison that treats `NULL` values safely.

  This is a NULL-safe inequality check (`a != b`, but `NULL` aware).
  """
  @spec sql_is_distinct_from(term(), term()) :: Macro.t()
  defmacro sql_is_distinct_from(a, b) do
    quote do
      fragment("? IS DISTINCT FROM ?", unquote(a), unquote(b))
    end
  end

  @doc """
  Concatenate a list of values into a single string.
  This can take either a list of values, a chain of string concatenations ("foo" <> "bar"),
  a string interpolation ("\#{foo} \#{bar}"), or a mix of the two.

  ## Examples

  ```
    import Ecto.Query
    import CB.QueryMacros

    from u in User,
      select: sql_concat([u.first_name, " ", u.last_name])

    from u in User,
      select: sql_concat(u.first_name <> " " <> u.last_name)

    from u in User,
      select: sql_concat("My name is \#{u.first_name} \#{u.last_name}")
  ```
  Note: use regular interpolation above - docstrings can't actually have real string interpolation so the hash is escaped.
  """
  @spec sql_concat(term()) :: Macro.t()
  defmacro sql_concat(ast) do
    concat_list = to_concat_list(ast)

    {sql_list, args} =
      Enum.reduce(concat_list, {[], []}, fn
        # literals need not be in args; let's just put them in the string directly
        literal, {sql, args} when is_binary(literal) ->
          {sql ++ ["'#{literal}'"], args}

        value, {sql, args} ->
          {sql ++ ["?::text"], args ++ [value]}
      end)

    sql = "concat(#{Enum.join(sql_list, ", ")})"

    quote do
      fragment(unquote(sql), unquote_splicing(args))
    end
  end

  @doc """
  Generate a SQL `CASE` statement with a list of conditions and results in a do block.
  Semantically equivalent to elixir's `cond`.

  ## Examples

  ```
    import Ecto.Query
    import CB.QueryMacros

    # with an `else`
    from u in User,
      select: sql_cond do
        ilike(u.first_name, ^"%joe%") -> ^"Joe"
        ilike(u.first_name, ^"%bob%") -> ^"Bob"
        true -> ^"Other"
      end

    # without an `else`
    from u in User,
      select: sql_cond do
        ilike(u.first_name, ^"%joe%") -> ^"Joe"
        ilike(u.first_name, ^"%bob%") -> ^"Bob"
      end
  ```
  """
  @spec sql_cond(keyword()) :: Macro.t()
  defmacro sql_cond(do: block) do
    {pairs, else_expr} = block |> extract_pairs() |> split_else(true)

    sql =
      "CASE " <>
        Enum.map_join(pairs, " ", fn _ -> "WHEN ? THEN ?" end) <>
        if(else_expr, do: " ELSE ?", else: "") <>
        " END"

    args =
      pairs
      |> Enum.flat_map(fn {cond_ast, result_ast} -> [cond_ast, result_ast] end)
      |> then(fn xs -> if else_expr, do: xs ++ [else_expr], else: xs end)

    quote do
      fragment(unquote(sql), unquote_splicing(args))
    end
  end

  @doc """
  Generate a SQL `CASE` statement with a comparand, and a list of matchers and results in a do block.
  Semantically equivalent to elixir's `case`.

  ## Examples

  ```
    import Ecto.Query
    import CB.QueryMacros

    # with an `else`
    from u in User,
      select: sql_case u.first_name do
        u.other_first_name -> "same as other"
        "joe" -> "Joe"
        "bob"  -> "Bob"
        _ -> "Other"
      end

    # without an `else`
    from u in User,
      select: sql_case u.first_name do
        u.other_first_name -> "same as other"
        "joe" -> "Joe"
        "bob" -> "Bob"
      end
  ```
  """
  @spec sql_case(term(), keyword()) :: Macro.t()
  defmacro sql_case(comparand, do: block) do
    {pairs, else_expr} = block |> extract_pairs() |> split_else(:_)

    sql =
      "CASE " <>
        "? " <>
        Enum.map_join(pairs, " ", fn _ -> "WHEN ? THEN ?" end) <>
        if(else_expr, do: " ELSE ?", else: "") <>
        " END"

    args =
      pairs
      |> Enum.flat_map(fn {cond_ast, result_ast} -> [cond_ast, result_ast] end)
      |> then(fn xs -> if else_expr, do: xs ++ [else_expr], else: xs end)

    quote do
      fragment(unquote(sql), unquote(comparand), unquote_splicing(args))
    end
  end

  @doc """
  Wrap PostgreSQL `string_agg` with optional `DISTINCT`, aggregate `ORDER BY`, and `FILTER` support.

  Supported call forms:

  - `sql_string_agg(expr)`
  - `sql_string_agg(expr, opts)`
  - `sql_string_agg(expr, delimiter)`
  - `sql_string_agg(expr, delimiter, opts)`

  Options:

  - `:distinct` - when true, emit `DISTINCT`
  - `:order_by` - a field or list like `[asc: expr, desc: other_expr]`
  - `:filter` - a keyword list like `[where: expr]`

  ## Examples

  ```
    from j in Job,
      select: sql_string_agg(j.job_name)

    from j in Job,
      select: sql_string_agg(j.job_name, order_by: [asc: j.id])

    from j in Job,
      select: sql_string_agg(j.job_name, "|")

    from j in Job,
      select: sql_string_agg(j.job_name, "|", order_by: [asc: j.id])

    from j in Job,
      select: sql_string_agg(j.job_name, ", ", distinct: true, filter: [where: not is_nil(j.job_name)])
  ```
  """
  @spec sql_string_agg(term()) :: Macro.t()
  @spec sql_string_agg(term(), keyword() | binary()) :: Macro.t()
  @spec sql_string_agg(term(), term(), keyword()) :: Macro.t()
  defmacro sql_string_agg(expr, second_arg \\ ", ", third_arg \\ []) do
    {delimiter, opts} =
      if keyword_ast?(second_arg) and third_arg == [] do
        {", ", second_arg}
      else
        {second_arg, third_arg}
      end

    distinct? = Keyword.get(opts, :distinct, false)
    order_by = Keyword.get(opts, :order_by)
    filter = Keyword.get(opts, :filter, []) |> Keyword.get(:where)

    {order_by_args, order_by_sqls} = parse_order_bys(order_by)

    distinct_sql = if distinct?, do: "DISTINCT ", else: ""
    delimiter_sql = if is_binary(delimiter), do: "'#{delimiter}'", else: "?"
    order_by_sql = if order_by, do: " ORDER BY #{Enum.join(order_by_sqls, ", ")}", else: ""
    filter_sql = if filter, do: " FILTER (WHERE ?)", else: ""

    sql = "string_agg(#{distinct_sql}?::text, #{delimiter_sql}#{order_by_sql})#{filter_sql}"

    args =
      [expr] ++
        if(is_binary(delimiter), do: [], else: [delimiter]) ++
        order_by_args ++
        if filter, do: [filter], else: []

    quote do
      fragment(unquote(sql), unquote_splicing(args))
    end
  end

  defp keyword_ast?(value) when is_list(value), do: Keyword.keyword?(value)
  defp keyword_ast?(_value), do: false

  @doc """
  Wrap PostgreSQL `jsonb_agg` with optional `DISTINCT`, aggregate `ORDER BY`, and `FILTER` support.

  Options:

  - `:distinct` - when true, emit `DISTINCT`
  - `:order_by` - a field or list like `[asc: expr, desc: other_expr]`
  - `:filter` - a keyword list like `[where: expr]`

  ## Examples

  ```
    from m in Member,
      select: sql_jsonb_agg(sql_jsonb_build_object(%{"id" => m.id}), order_by: [asc: m.id])

    from m in Member,
      select: sql_jsonb_agg(m.id, distinct: true, filter: [where: m.id > 0])
  ```
  """
  @spec sql_jsonb_agg(term(), keyword()) :: Macro.t()
  defmacro sql_jsonb_agg(expr, opts \\ []) do
    distinct? = Keyword.get(opts, :distinct, false)
    order_by = Keyword.get(opts, :order_by)
    filter = Keyword.get(opts, :filter, []) |> Keyword.get(:where)

    {order_by_args, order_by_sqls} = parse_order_bys(order_by)

    distinct_sql = if distinct?, do: "DISTINCT ", else: ""
    order_by_sql = if order_by, do: " ORDER BY #{Enum.join(order_by_sqls, ", ")}", else: ""
    where_sql = if filter, do: " FILTER (WHERE ?)", else: ""

    sql = "jsonb_agg(#{distinct_sql}?#{order_by_sql})#{where_sql}"

    args = [expr] ++ order_by_args ++ if filter, do: [filter], else: []

    quote do
      fragment(unquote(sql), unquote_splicing(args))
    end
  end

  @doc """
  Wrap PostgreSQL `array_agg` with optional `DISTINCT`, aggregate `ORDER BY`, and `FILTER` support.

  Options:

  - `:distinct` - when true, emit `DISTINCT`
  - `:order_by` - a field or list like `[asc: expr, desc: other_expr]`
  - `:filter` - a keyword list like `[where: expr]`
  """
  @spec sql_array_agg(term(), keyword()) :: Macro.t()
  defmacro sql_array_agg(expr, opts \\ []) do
    distinct? = Keyword.get(opts, :distinct, false)
    order_by = Keyword.get(opts, :order_by)
    filter = Keyword.get(opts, :filter, []) |> Keyword.get(:where)

    {order_by_args, order_by_sqls} = parse_order_bys(order_by)

    distinct_sql = if distinct?, do: "DISTINCT ", else: ""
    order_by_sql = if order_by, do: " ORDER BY #{Enum.join(order_by_sqls, ", ")}", else: ""
    filter_sql = if filter != nil, do: " FILTER (WHERE ?)", else: ""

    sql = "array_agg(#{distinct_sql}?#{order_by_sql})#{filter_sql}"

    args = [expr] ++ order_by_args ++ if filter != nil, do: [filter], else: []

    quote do
      fragment(unquote(sql), unquote_splicing(args))
    end
  end

  @doc """
  Apply a PostgreSQL aggregate `FILTER (WHERE ...)` clause to an expression.

  This is mainly useful for composing with aggregate macros via the pipe operator.

  ## Example

  ```
    from j in Job,
      select: sql_jsonb_agg(j.id) |> sql_filter(where: j.id > 10)
  ```
  """
  @spec sql_filter(term(), keyword()) :: Macro.t()
  defmacro sql_filter(expr, where: filter) do
    quote do
      fragment("? FILTER (WHERE ?)", unquote(expr), unquote(filter))
    end
  end

  @doc """
  Build a PostgreSQL JSONB object from map or key/value pair syntax.

  Accepts either a map-like AST or a list of `{key, value}` pairs. Literal string and atom keys are emitted
  directly into the fragment, while dynamic keys and values are parameterized.

  ## Examples

  ```
    from m in Member,
      select: sql_jsonb_build_object(%{"id" => m.id, "name" => m.full_name})

    from m in Member,
      select: sql_jsonb_build_object([{m.entity_type, m.id}, {"active", m.is_active}])
  ```
  """
  @spec sql_jsonb_build_object(term()) :: Macro.t()
  defmacro sql_jsonb_build_object(pairs) do
    {args, sqls} =
      case pairs do
        {:%{}, _, pairs_list} -> pairs_list
        pairs when is_list(pairs) -> pairs
      end
      |> Enum.flat_map(fn {key, value} ->
        [key, value]
      end)
      |> Enum.reduce({[], []}, fn
        value, {args, sqls} when is_binary(value) ->
          {args, sqls ++ ["'#{value}'"]}

        value, {args, sqls} when is_atom(value) ->
          {args, sqls ++ ["'#{Atom.to_string(value)}'"]}

        value, {args, sqls} ->
          {args ++ [value], sqls ++ ["?"]}
      end)

    sqls = Enum.join(sqls, ", ")

    sql = "jsonb_build_object(#{sqls})"

    quote do
      fragment(unquote(sql), unquote_splicing(args))
    end
  end

  @doc """
  Wrap PostgreSQL `NULLIF`.

  Literal string and numeric comparands are emitted directly into the fragment; other values are parameterized.

  ## Examples

  ```
    from j in Job,
      select: sql_nullif(j.job_name, "")

    from j in Job,
      select: sql_nullif(j.id, 0)
  ```
  """
  @spec sql_nullif(term(), term()) :: Macro.t()
  defmacro sql_nullif(expr, comparand) when is_binary(comparand) do
    sql = "NULLIF(?, '#{comparand}')"

    quote do
      fragment(unquote(sql), unquote(expr))
    end
  end

  defmacro sql_nullif(expr, comparand) when is_integer(comparand) or is_float(comparand) do
    sql = "NULLIF(?, #{comparand})"

    quote do
      fragment(unquote(sql), unquote(expr))
    end
  end

  defmacro sql_nullif(expr, comparand) do
    sql = "NULLIF(?, ?)"

    quote do
      fragment(unquote(sql), unquote(expr), unquote(comparand))
    end
  end

  # ——— Helpers (compile-time) ———

  defp parse_order_bys(nil), do: {[], []}

  defp parse_order_bys(order_by) when is_list(order_by) do
    Enum.reduce(order_by, {[], []}, &do_parse_order_bys/2)
  end

  defp parse_order_bys(order_by) do
    do_parse_order_bys(order_by, {[], []})
  end

  defp do_parse_order_bys(order_by, {args, sqls} = _acc) do
    case order_by do
      {:asc, field} -> {args ++ [field], sqls ++ ["? ASC"]}
      {:desc, field} -> {args ++ [field], sqls ++ ["? DESC"]}
      {:asc_nulls_first, field} -> {args ++ [field], sqls ++ ["? ASC NULLS FIRST"]}
      {:asc_nulls_last, field} -> {args ++ [field], sqls ++ ["? ASC NULLS LAST"]}
      {:desc_nulls_first, field} -> {args ++ [field], sqls ++ ["? DESC NULLS FIRST"]}
      {:desc_nulls_last, field} -> {args ++ [field], sqls ++ ["? DESC NULLS LAST"]}
      # default to ASC if just a field is given
      field -> {args ++ [field], sqls ++ ["? ASC"]}
    end
  end

  # Turn the `do ... -> ...` block into [{cond_ast, result_ast}, ...]
  defp extract_pairs({:__block__, _, lines}), do: Enum.map(lines, &extract_pair/1)
  defp extract_pairs(lines) when is_list(lines), do: Enum.map(lines, &extract_pair/1)
  defp extract_pairs(single_clause), do: [extract_pair(single_clause)]

  defp extract_pair({:->, _, [[cond_ast], body]}) do
    {cond_ast, unwrap_block(body)}
  end

  defp unwrap_block({:__block__, _, exprs}), do: List.last(exprs)
  defp unwrap_block(expr), do: expr

  # If the last clause is `_ -> expr` or `true -> expr`, treat it as ELSE.
  defp split_else([], true), do: raise(ArgumentError, "sql_cond requires at least one clause")
  defp split_else([], :_), do: raise(ArgumentError, "sql_case requires at least one clause")

  defp split_else(pairs, true = _else_matcher) do
    case List.last(pairs) do
      {:{}, _, _} ->
        {pairs, nil}

      {true, else_ast} ->
        {Enum.drop(pairs, -1), else_ast}

      _ ->
        {pairs, nil}
    end
  end

  defp split_else(pairs, :_ = _else_matcher) do
    case List.last(pairs) do
      {:{}, _, _} ->
        {pairs, nil}

      {{:_, _, _}, else_ast} ->
        {Enum.drop(pairs, -1), else_ast}

      _ ->
        {pairs, nil}
    end
  end

  # from just a plain, dumb list
  defp to_concat_list(list) when is_list(list), do: list
  # from concat chains like "foo" <> table.field <> "bar"
  defp to_concat_list({:<>, _, [left, right]}), do: to_concat_list(left) ++ to_concat_list(right)
  # from interpolation like "#{f.first_name} #{f.last_name}"
  defp to_concat_list({:<<>>, _, args}), do: Enum.map(args, &unwrap_from_implied_to_string/1)
  defp to_concat_list(item), do: [item]

  # unwraps an implicit call to Kernel.to_string that happens when you
  # interpolate a string. We just want the chunk you put in, not the to_string.
  # the :"::" is a casting operator, and the :. is the dot operator in Kernel.to_string
  defp unwrap_from_implied_to_string(
         {:"::", _, [{{:., _, [Kernel, :to_string]}, _, [value]}, _]}
       ),
       do: value

  defp unwrap_from_implied_to_string(value), do: value
end
