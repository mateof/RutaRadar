defmodule RutaRadar.Recorder do
  use GenServer

  alias RutaRadar.{Evidence, Notifier, Repo, Targets}
  alias RutaRadar.Probe.{Classifier, Trace}
  alias RutaRadar.Targets.{Check, Incident, Target}

  @cert_warning_days 14

  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  def record(%Target{} = target, status, reason, data),
    do: GenServer.call(__MODULE__, {:record, target.id, status, reason, data}, 30_000)

  def record_connection(baseline), do: GenServer.call(__MODULE__, {:connection, baseline}, 30_000)

  @impl true
  def init(_opts), do: {:ok, %{}}

  @impl true
  def handle_call({:record, target_id, status, reason, data}, _from, state) do
    case Repo.get(Target, target_id) do
      nil ->
        {:reply, {:error, :not_found}, state}

      target ->
        check = insert_check(target.id, status, data)
        target = update_target(target, check, status, reason, data)
        incident = track_incident(target, check, status, reason, data)
        maybe_warn_certificate(target)
        Targets.broadcast(target, {:target_checked, target, check, incident})
        {:reply, {:ok, check}, state}
    end
  end

  def handle_call({:connection, baseline}, _from, state) do
    status = if baseline["online"], do: "ok", else: "offline"
    check = insert_check(nil, status, baseline)
    incident = track_connection(check, status)
    Targets.broadcast_global({:connection_checked, check, incident})
    {:reply, {:ok, check}, state}
  end

  @impl true
  def handle_cast({:trace, incident_id, trace}, state) do
    with %Incident{} = incident <- Repo.get(Incident, incident_id) do
      details = incident |> Incident.details() |> Map.put("trace", trace)
      incident |> Ecto.Changeset.change(details: Evidence.canonical(details)) |> Repo.update!()
    end

    {:noreply, state}
  end

  defp insert_check(target_id, status, data) do
    at = DateTime.utc_now()
    json = Evidence.canonical(data)
    prev = Targets.last_hash(target_id) || Evidence.genesis()

    Repo.insert!(%Check{
      target_id: target_id,
      at: at,
      status: status,
      data: json,
      prev_hash: prev,
      hash: Evidence.link(prev, at, status, json)
    })
  end

  defp update_target(target, check, status, reason, data) do
    at = DateTime.truncate(check.at, :second)

    cert =
      data["routes"]
      |> Enum.find_value(&(&1["source"] == "dns" && &1["cert_expires"]))
      |> case do
        nil -> target.cert_expires_at
        iso -> iso |> DateTime.from_iso8601() |> elem(1) |> DateTime.truncate(:second)
      end

    Targets.save_result(target, %{
      last_status: status,
      last_reason: reason,
      last_checked_at: at,
      status_since:
        if(target.last_status == status and target.status_since,
          do: target.status_since,
          else: at
        ),
      cert_expires_at: cert,
      chain_head: check.hash
    })
  end

  defp track_incident(target, check, status, reason, data) do
    open = Targets.open_incident(target.id)
    at = DateTime.truncate(check.at, :second)
    bad = Classifier.bad?(status)

    cond do
      bad and is_nil(open) ->
        failing = failing_ips(data)

        incident =
          Repo.insert!(%Incident{
            target_id: target.id,
            kind: status,
            started_at: at,
            checks_count: 1,
            details:
              Evidence.canonical(%{
                "kinds" => [status],
                "reason" => reason,
                "first_check" => check.hash,
                "failing_ips" => failing,
                "working_ips" => working_ips(data),
                "hayahora_listed" => get_in(data, ["hayahora", "listed"]) || [],
                "public_ip" => get_in(data, ["connection", "trace", "ip"])
              })
          })

        start_trace(incident, failing)
        incident

      bad ->
        details = Incident.details(open)
        kinds = Enum.uniq((details["kinds"] || []) ++ [status])

        details =
          details
          |> Map.put("kinds", kinds)
          |> Map.put("last_check", check.hash)
          |> Map.update("failing_ips", failing_ips(data), &Enum.uniq(&1 ++ failing_ips(data)))
          |> Map.update("working_ips", working_ips(data), &Enum.uniq(&1 ++ working_ips(data)))
          |> Map.update(
            "hayahora_listed",
            [],
            &Enum.uniq(&1 ++ (get_in(data, ["hayahora", "listed"]) || []))
          )

        incident =
          open
          |> Ecto.Changeset.change(
            checks_count: open.checks_count + 1,
            kind: Targets.worst([open.kind, status]),
            details: Evidence.canonical(details)
          )
          |> Repo.update!()

        if incident.checks_count == 2 and target.notify,
          do: Notifier.incident_opened(target, incident)

        incident

      open ->
        details = open |> Incident.details() |> Map.put("closing_check", check.hash)

        incident =
          open
          |> Ecto.Changeset.change(ended_at: at, details: Evidence.canonical(details))
          |> Repo.update!()

        if Incident.confirmed?(incident) and target.notify,
          do: Notifier.incident_closed(target, incident)

        incident

      true ->
        nil
    end
  end

  defp track_connection(check, status) do
    open = Targets.open_incident(nil)
    at = DateTime.truncate(check.at, :second)

    cond do
      status == "offline" and is_nil(open) ->
        Repo.insert!(%Incident{
          kind: "offline",
          started_at: at,
          details: Evidence.canonical(%{"first_check" => check.hash})
        })

      status == "offline" ->
        open |> Ecto.Changeset.change(checks_count: open.checks_count + 1) |> Repo.update!()

      open ->
        incident = open |> Ecto.Changeset.change(ended_at: at) |> Repo.update!()
        if Incident.confirmed?(incident), do: Notifier.connection_restored(incident)
        incident

      true ->
        nil
    end
  end

  defp start_trace(_incident, []), do: :ok

  defp start_trace(incident, [ip | _]) do
    if Application.get_env(:ruta_radar, :traces, true) do
      Task.Supervisor.start_child(RutaRadar.TaskSupervisor, fn ->
        GenServer.cast(__MODULE__, {:trace, incident.id, Trace.run(ip)})
      end)
    end
  end

  defp failing_ips(data) do
    for %{"source" => "dns", "verdict" => verdict, "ip" => ip} <- data["routes"] || [],
        verdict != "ok",
        do: ip
  end

  defp working_ips(data) do
    for %{"verdict" => "ok", "ip" => ip} <- data["routes"] || [], do: ip
  end

  defp maybe_warn_certificate(%Target{cert_expires_at: nil}), do: :ok

  defp maybe_warn_certificate(%Target{} = target) do
    now = DateTime.utc_now()
    days = DateTime.diff(target.cert_expires_at, now, :day)

    recently_warned =
      target.cert_warned_at && DateTime.diff(now, target.cert_warned_at, :day) < 3

    if days <= @cert_warning_days and not recently_warned and target.notify do
      Targets.save_result(target, %{cert_warned_at: DateTime.truncate(now, :second)})
      Notifier.certificate_expiring(target, days)
    end
  end
end
