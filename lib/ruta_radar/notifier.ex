defmodule RutaRadar.Notifier do
  alias RutaRadar.{Accounts, Emails, Format, Repo, Settings, Telegram}
  alias RutaRadar.Accounts.User
  alias RutaRadar.Probe.Classifier
  alias RutaRadar.Targets.{Incident, Target}
  alias RutaRadar.Telegram.Chats

  import RutaRadar.Telegram, only: [escape: 1]

  @emoji %{
    "blocked" => "⛔",
    "partial" => "🟠",
    "down" => "🔴",
    "origin_down" => "🛠",
    "dns_blocked" => "🚫",
    "dns_error" => "❓",
    "offline" => "📴",
    "ok" => "✅"
  }

  def emoji(kind), do: Map.get(@emoji, kind, "•")

  def incident_opened(%Target{} = target, %Incident{} = incident) do
    details = Incident.details(incident)
    title = "#{emoji(incident.kind)} #{Classifier.label(incident.kind)}: #{target.name}"

    lines =
      [
        details["reason"],
        "Desde las #{Format.time(incident.started_at)} (#{Format.datetime(incident.started_at)}).",
        listed(details)
      ]
      |> Enum.reject(&(&1 in [nil, ""]))

    deliver(owner(target), title, lines, link("/incidentes/#{incident.id}"))
  end

  def incident_closed(%Target{} = target, %Incident{} = incident) do
    title = "✅ #{target.name} vuelve a responder"

    lines = [
      "#{Classifier.label(incident.kind)} durante #{Format.duration(Incident.duration_seconds(incident))}.",
      "De #{Format.datetime(incident.started_at)} a #{Format.time(incident.ended_at)}, #{incident.checks_count} comprobaciones guardadas como prueba."
    ]

    deliver(owner(target), title, lines, link("/incidentes/#{incident.id}"))
  end

  def connection_restored(%Incident{} = incident) do
    title = "📶 Tu conexión ha vuelto"

    lines = [
      "Sin Internet durante #{Format.duration(Incident.duration_seconds(incident))}: de #{Format.datetime(incident.started_at)} a #{Format.time(incident.ended_at)}.",
      "Queda registrado para reclamar al operador si lo necesitas."
    ]

    for user <- Accounts.list_active(), user.notify_connection do
      deliver(user, title, lines, link("/incidentes/#{incident.id}"))
    end
  end

  def certificate_expiring(%Target{} = target, days) do
    title = "🔐 El certificado de #{target.name} caduca pronto"

    lines = [
      if(days <= 0,
        do: "Ya ha caducado.",
        else: "Quedan #{days} días (#{Format.datetime(target.cert_expires_at)})."
      ),
      "Afecta a #{target.host}."
    ]

    deliver(owner(target), title, lines, link("/objetivos/#{target.id}"))
  end

  def deliver(nil, _title, _lines, _url), do: :skipped

  def deliver(%User{} = user, title, lines, url) do
    if Application.get_env(:ruta_radar, :notifications_async, true) do
      Task.Supervisor.start_child(RutaRadar.TaskSupervisor, fn ->
        send_all(user, title, lines, url)
      end)
    else
      send_all(user, title, lines, url)
    end
  end

  defp send_all(user, title, lines, url) do
    telegram =
      if Telegram.enabled?() and user.notify_telegram do
        text = "<b>#{escape(title)}</b>\n" <> Enum.map_join(lines, "\n", &escape/1)
        buttons = if url, do: [[%{text: "Abrir en RutaRadar", url: url}]], else: nil
        Enum.map(Chats.list(user), &Telegram.send_message(&1.chat_id, text, buttons: buttons))
      else
        []
      end

    email =
      if user.notify_email and user.email,
        do: Emails.notice(user, title, lines, url),
        else: :skipped

    %{telegram: telegram, email: email}
  end

  def send_test(%User{} = user) do
    send_all(
      user,
      "🧪 Prueba de RutaRadar",
      ["Si lees esto, los avisos te llegan bien.", "Usuario: #{User.label(user)}."],
      link("/")
    )
  end

  defp owner(%Target{user_id: user_id}) do
    case Repo.get(User, user_id) do
      %User{active: true} = user -> user
      _ -> nil
    end
  end

  defp listed(%{"hayahora_listed" => [_ | _] = ips}),
    do: "hayahora.futbol lista como bloqueadas: #{Enum.join(ips, ", ")}."

  defp listed(_), do: nil

  defp link(path) do
    case Settings.public_url() do
      nil -> nil
      base -> base <> path
    end
  end
end
