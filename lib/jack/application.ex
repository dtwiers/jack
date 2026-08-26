defmodule Jack.Application do
  use Application

  @moduledoc false

  alias Jack.Ripper.StartupReconciler

  @impl true
  def start(_type, _args) do
    children =
      [
        oidc_provider_worker(),
        JackWeb.Telemetry,
        Jack.Repo,
        {Oban, Application.fetch_env!(:jack, Oban)},
        {DNSCluster, query: Application.get_env(:jack, :dns_cluster_query) || :ignore},
        {Phoenix.PubSub, name: Jack.PubSub},
        {Task.Supervisor, name: Jack.DriveTaskSupervisor},
        Jack.MasterStatus,
        JackWeb.Endpoint
      ]
      |> List.flatten()

    opts = [strategy: :one_for_one, name: Jack.Supervisor]

    with {:ok, supervisor} <- Supervisor.start_link(children, opts),
         :ok <- StartupReconciler.reconcile() do
      {:ok, supervisor}
    end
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
