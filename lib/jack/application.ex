defmodule Jack.Application do
  use Application

  @moduledoc false

  alias Jack.Ripper.Staging
  alias Jack.Ripper.StartupReconciler
  require Logger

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
         :ok <- ensure_configured_staging_root(),
         :ok <- StartupReconciler.reconcile() do
      resume_rip_queue()
      {:ok, supervisor}
    end
  end

  defp ensure_configured_staging_root do
    if Application.get_env(:jack, :rip, [])[:create_staging_root] do
      case Staging.ensure_root() do
        :ok ->
          :ok

        {:error, reason} ->
          Logger.warning("Could not create Rip staging root: #{inspect(reason)}")
          :ok
      end
    else
      :ok
    end
  end

  defp resume_rip_queue do
    if Application.get_env(:jack, Oban, [])[:testing] != :manual do
      case Oban.resume_queue(queue: :rip, local_only: true) do
        :ok -> :ok
        {:error, reason} -> Logger.warning("Could not resume Rip queue: #{inspect(reason)}")
      end
    end

    :ok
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
