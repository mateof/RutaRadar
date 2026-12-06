defmodule RutaRadar.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children =
      [
        RutaRadarWeb.Telemetry,
        RutaRadar.Repo,
        {Ecto.Migrator,
         repos: Application.fetch_env!(:ruta_radar, :ecto_repos), skip: skip_migrations?()},
        {Phoenix.PubSub, name: RutaRadar.PubSub},
        {Task.Supervisor, name: RutaRadar.TaskSupervisor},
        RutaRadar.Auth.Throttle,
        RutaRadar.Recorder,
        {Task, &RutaRadar.Accounts.bootstrap_admin/0}
      ] ++
        workers() ++
        [RutaRadarWeb.Endpoint]

    Supervisor.start_link(children, strategy: :one_for_one, name: RutaRadar.Supervisor)
  end

  @impl true
  def config_change(changed, _new, removed) do
    RutaRadarWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  defp workers do
    if Application.get_env(:ruta_radar, :start_workers, true),
      do: [RutaRadar.Hayahora, RutaRadar.Scheduler, RutaRadar.Telegram.Bot],
      else: []
  end

  defp skip_migrations? do
    System.get_env("RELEASE_NAME") == nil
  end
end
