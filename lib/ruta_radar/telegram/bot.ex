defmodule RutaRadar.Telegram.Bot do
  use GenServer

  alias RutaRadar.{Format, Monitor, Reports, Settings, Targets, Telegram}
  alias RutaRadar.Accounts.User
  alias RutaRadar.Probe.Classifier
  alias RutaRadar.Targets.Incident
  alias RutaRadar.Telegram.Chats

  import RutaRadar.Telegram, only: [escape: 1]

  require Logger

  @max_link_attempts 5
  @attempt_window_ms :timer.minutes(10)

  @commands [
    %{command: "estado", description: "Estado de tus servicios"},
    %{command: "incidentes", description: "Últimos incidentes"},
    %{command: "comprobar", description: "Comprobar todo ahora"},
    %{command: "informe", description: "Informe con pruebas: /informe 7 (días)"},
    %{command: "desvincular", description: "Dejar de recibir avisos en este chat"}
  ]

  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @impl true
  def init(_opts) do
    Settings.subscribe()
    send(self(), :setup)
    {:ok, %{offset: nil, token: nil, polling: false, attempts: %{}}}
  end

  @impl true
  def handle_info(:setup, state) do
    if Telegram.enabled?() do
      Telegram.set_commands(@commands)
      Telegram.bot_username()
      send(self(), :poll)
      {:noreply, %{state | polling: true, token: Telegram.token(), offset: nil}}
    else
      {:noreply, %{state | polling: false, token: nil}}
    end
  end

  def handle_info(:poll, state) do
    cond do
      !Telegram.enabled?() ->
        {:noreply, %{state | polling: false, token: nil}}

      Telegram.token() != state.token ->
        send(self(), :setup)
        {:noreply, state}

      true ->
        state = poll(state)
        send(self(), :poll)
        {:noreply, state}
    end
  end

  def handle_info({:settings_saved, _settings}, %{polling: false} = state) do
    send(self(), :setup)
    {:noreply, state}
  end

  def handle_info(_msg, state), do: {:noreply, state}

  defp poll(state) do
    case Telegram.get_updates(state.offset) do
      {:ok, updates} ->
        state = Enum.reduce(updates, state, &safe_handle/2)

        case List.last(updates) do
          nil -> state
          last -> %{state | offset: last["update_id"] + 1}
        end

      {:error, reason} ->
        Logger.warning("Telegram polling error: #{inspect(reason)}")
        Process.sleep(5_000)
        state
    end
  end

  defp safe_handle(update, state) do
    handle_update(update, state)
  rescue
    e ->
      Logger.error("Telegram update failed: " <> Exception.format(:error, e, __STACKTRACE__))
      state
  end

  def handle_update(
        %{
          "message" =>
            %{"chat" => %{"id" => chat_id, "type" => "private"}, "text" => text} = message
        },
        state
      ) do
    command(chat_id, String.trim(text), message, state)
  end

  def handle_update(_update, state), do: state

  defp command(chat_id, "/start " <> code, message, state) do
    case allow_attempt(state, chat_id) do
      {:error, state} ->
        reply(chat_id, "Demasiados intentos. Espera unos minutos y genera un enlace nuevo.")
        state

      {:ok, state} ->
        info = %{
          chat_id: chat_id,
          username: get_in(message, ["from", "username"]),
          first_name: get_in(message, ["from", "first_name"])
        }

        case Chats.redeem(code, info) do
          {:ok, chat} ->
            user = RutaRadar.Accounts.get_user(chat.user_id)

            reply(
              chat_id,
              "Chat vinculado a <b>#{escape(User.label(user))}</b>. Aquí recibirás los avisos de RutaRadar.\n\n" <>
                help()
            )

          {:error, :expired} ->
            reply(chat_id, "El enlace ha caducado. Genera otro en Ajustes → Avisos.")

          {:error, _} ->
            reply(chat_id, "El enlace no es válido o ya se usó. Genera otro en Ajustes → Avisos.")
        end

        state
    end
  end

  defp command(chat_id, text, _message, state) do
    case Chats.get_by_chat_id(chat_id) do
      nil ->
        reply(
          chat_id,
          "Este bot es privado. Entra en RutaRadar, ve a <b>Ajustes → Avisos</b> y pulsa <b>Vincular Telegram</b>."
        )

      chat ->
        linked_command(chat.user, chat_id, text)
    end

    state
  end

  defp linked_command(user, chat_id, "/estado" <> _), do: reply(chat_id, status_text(user))

  defp linked_command(user, chat_id, "/incidentes" <> _) do
    case Targets.list_incidents(user, limit: 8, confirmed: true) do
      [] ->
        reply(chat_id, "Sin incidentes registrados.")

      incidents ->
        reply(
          chat_id,
          "<b>Últimos incidentes</b>\n" <> Enum.map_join(incidents, "\n", &incident_line/1)
        )
    end
  end

  defp linked_command(user, chat_id, "/comprobar" <> _) do
    targets = Targets.list(user) |> Enum.filter(& &1.enabled)
    Enum.each(targets, &Monitor.check_now/1)
    reply(chat_id, "Comprobando #{length(targets)} servicios. Usa /estado en un minuto.")
  end

  defp linked_command(user, chat_id, "/informe" <> rest) do
    days =
      case Integer.parse(String.trim(rest)) do
        {n, _} when n in 1..90 -> n
        _ -> 7
      end

    reply(chat_id, "Generando el informe de los últimos #{days} días…")

    Task.Supervisor.start_child(RutaRadar.TaskSupervisor, fn ->
      to = DateTime.utc_now()
      from = DateTime.add(to, -days * 86_400)
      ids = user |> Targets.list() |> Enum.map(& &1.id)

      case Reports.generate(user, %{"target_ids" => ids, "from" => from, "to" => to}) do
        {:ok, report} ->
          Telegram.send_document(
            chat_id,
            Reports.filename(report),
            File.read!(Reports.path(report)),
            "Informe de #{days} días · SHA-256 <code>#{String.slice(report.sha256, 0, 16)}…</code>"
          )

        {:error, reason} ->
          reply(chat_id, "No se pudo generar el informe: #{escape(inspect(reason))}")
      end
    end)
  end

  defp linked_command(_user, chat_id, "/desvincular" <> _) do
    Chats.revoke_chat(chat_id)
    reply(chat_id, "Chat desvinculado. Ya no recibirás avisos aquí.")
  end

  defp linked_command(_user, chat_id, _text), do: reply(chat_id, help())

  def status_text(user) do
    case Targets.list(user) do
      [] ->
        "Aún no vigilas ningún servicio. Añade uno desde la web."

      targets ->
        "<b>Estado</b>\n" <>
          Enum.map_join(targets, "\n", fn t ->
            "#{RutaRadar.Notifier.emoji(t.last_status || "ok")} <b>#{escape(t.name)}</b>: #{Classifier.label(t.last_status)} · #{Format.relative(t.last_checked_at)}"
          end)
    end
  end

  defp incident_line(%Incident{} = incident) do
    name = if incident.target, do: incident.target.name, else: "Tu conexión"

    "#{RutaRadar.Notifier.emoji(incident.kind)} #{escape(name)} · #{Format.datetime(incident.started_at)} · #{Format.duration(Incident.duration_seconds(incident))}#{if Incident.ongoing?(incident), do: " (sigue)", else: ""}"
  end

  defp allow_attempt(state, chat_id) do
    now = System.monotonic_time(:millisecond)

    recent =
      state.attempts |> Map.get(chat_id, []) |> Enum.filter(&(now - &1 < @attempt_window_ms))

    if length(recent) >= @max_link_attempts,
      do: {:error, %{state | attempts: Map.put(state.attempts, chat_id, recent)}},
      else: {:ok, %{state | attempts: Map.put(state.attempts, chat_id, [now | recent])}}
  end

  defp help, do: Enum.map_join(@commands, "\n", &"/#{&1.command} · #{&1.description}")

  defp reply(chat_id, text), do: Telegram.send_message(chat_id, text)
end
