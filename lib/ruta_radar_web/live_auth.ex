defmodule RutaRadarWeb.LiveAuth do
  import Phoenix.Component, only: [assign: 3]
  import Phoenix.LiveView

  alias RutaRadar.{Auth, Hayahora, Scheduler, Targets}
  alias RutaRadar.Accounts.User
  alias RutaRadarWeb.UI

  def on_mount(:default, _params, session, socket) do
    case Auth.current_user(session) do
      %User{} = user ->
        socket =
          socket
          |> assign(:current_user, user)
          |> assign(:signals, signals())

        if connected?(socket) do
          Targets.subscribe_signals()
          Hayahora.subscribe()
        end

        {:cont, attach_hook(socket, :signals, :handle_info, &signal/2)}

      nil ->
        {:halt, redirect(socket, to: "/login")}
    end
  end

  def on_mount(:admin, _params, _session, socket) do
    if User.admin?(socket.assigns[:current_user]) do
      {:cont, socket}
    else
      {:halt, socket |> put_flash(:error, "Solo para administradores.") |> redirect(to: "/")}
    end
  end

  defp signal({:connection_checked, check, _incident}, socket) do
    {:halt, update_signals(socket, %{connection: check.status, connection_at: check.at})}
  end

  defp signal({:hayahora, status}, socket),
    do: {:halt, update_signals(socket, %{hayahora: hayahora(status)})}

  defp signal({:round_started, next}, socket),
    do: {:halt, update_signals(socket, %{running: true, next_round: next})}

  defp signal({:round_finished, _at}, socket),
    do: {:halt, update_signals(socket, %{running: false})}

  defp signal(_message, socket), do: {:cont, socket}

  defp update_signals(socket, changes),
    do: assign(socket, :signals, Map.merge(socket.assigns.signals, changes))

  def signals do
    check = Targets.latest_connection_check()
    scheduler = UI.safe_call(&Scheduler.state/0, %{running: false, next_round: nil})

    %{
      connection: check && check.status,
      connection_at: check && check.at,
      hayahora: hayahora(Hayahora.status()),
      running: scheduler.running,
      next_round: scheduler.next_round
    }
  end

  defp hayahora(status) do
    %{
      enabled: status.enabled,
      count: MapSet.size(status.ips),
      isp: Hayahora.isp_label(status.isp),
      error: status.error,
      fetched_at: status.fetched_at
    }
  end
end
