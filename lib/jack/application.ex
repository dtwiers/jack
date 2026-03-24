defmodule Jack.Application do
  use Application

  @moduledoc false

  @impl true
  def start(_type, _args) do
    children =
      [
        oidc_provider_worker(),
        JackWeb.Telemetry,
        Jack.Repo,
        {DNSCluster, query: Application.get_env(:jack, :dns_cluster_query) || :ignore},
        {Oban, Application.fetch_env!(:jack, Oban)},
        {Phoenix.PubSub, name: Jack.PubSub},
        Jack.Makemkvcon.DriveManager,
        Jack.Makemkvcon.RipManager,
        JackWeb.Endpoint,
        {Registry, keys: :unique, name: Jack.Ripper.DriveRegistry}
      ]
      |> List.flatten()

    opts = [strategy: :one_for_one, name: Jack.Supervisor]
    Supervisor.start_link(children, opts)
  end

  defp oidc_provider_worker do
    case Application.get_env(:jack, Jack.OpenIDProvider) do
      nil ->
        []

      %{issuer: issuer} when is_binary(issuer) ->
        [{Oidcc.ProviderConfiguration.Worker, %{name: Jack.OpenIDProvider, issuer: issuer}}]

      _ ->
        []
    end
  end

  @impl true
  def config_change(changed, _new, removed) do
    JackWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
