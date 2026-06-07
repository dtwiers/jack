defmodule Jack.MediaIdentity.ProviderKeys do
  @moduledoc false

  alias Jack.MediaIdentity.ProviderKey
  alias Jack.Repo

  @sources ~w(omdb tmdb tvdb)a

  def sources, do: @sources

  def api_key(source) do
    source
    |> source_string()
    |> get_key()
    |> case do
      nil -> nil
      %ProviderKey{api_key: api_key} -> api_key
    end
  end

  def configured?(source), do: is_binary(api_key(source))

  def key_statuses do
    Map.new(@sources, &{&1, configured?(&1)})
  end

  def put_api_key(source, api_key) when is_binary(api_key) do
    attrs = %{source: source_string(source), api_key: api_key}

    %ProviderKey{}
    |> ProviderKey.changeset(attrs)
    |> Repo.insert(
      on_conflict: {:replace, [:api_key, :updated_at]},
      conflict_target: [:source]
    )
  end

  def delete_api_key(source) do
    case get_key(source_string(source)) do
      nil -> {:ok, nil}
      provider_key -> Repo.delete(provider_key)
    end
  end

  def update_api_keys(params) when is_map(params) do
    params
    |> update_keys_transaction()
    |> unwrap_update_result()
  end

  defp update_keys_transaction(params) do
    Repo.transaction(fn ->
      Enum.reduce_while(@sources, :ok, &update_api_key_result(&1, &2, params))
    end)
  end

  defp update_api_key_result(source, _acc, params) do
    case update_api_key(source, params) do
      {:ok, _} -> {:cont, :ok}
      :ok -> {:cont, :ok}
      {:error, reason} -> Repo.rollback(reason)
    end
  end

  defp unwrap_update_result({:ok, :ok}), do: :ok
  defp unwrap_update_result({:error, reason}), do: {:error, reason}

  defp update_api_key(source, params) do
    key = source_string(source)
    value = params[key] || ""

    cond do
      clear?(params["clear_#{key}"]) ->
        delete_api_key(source)

      String.trim(value) != "" ->
        put_api_key(source, value)

      true ->
        :ok
    end
  end

  defp clear?("true"), do: true
  defp clear?("on"), do: true
  defp clear?(_), do: false

  defp get_key(source), do: Repo.get_by(ProviderKey, source: source)

  defp source_string(source) when source in @sources, do: Atom.to_string(source)
  defp source_string(source) when is_binary(source), do: source
end
