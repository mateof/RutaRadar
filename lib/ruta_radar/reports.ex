defmodule RutaRadar.Reports do
  import Ecto.Query

  alias RutaRadar.{Evidence, Hayahora, Local, Repo, Settings, Targets, Timestamp}
  alias RutaRadar.Accounts.User
  alias RutaRadar.Reports.{Html, Report}
  alias RutaRadar.Targets.{Check, Incident}

  @topic "reports"

  def subscribe(%User{id: id}), do: Phoenix.PubSub.subscribe(RutaRadar.PubSub, "#{@topic}:#{id}")

  def list(%User{id: user_id}),
    do:
      Repo.all(from r in Report, where: r.user_id == ^user_id, order_by: [desc: r.id], limit: 100)

  def get(%User{id: user_id}, id), do: Repo.get_by(Report, id: id, user_id: user_id)

  def dir do
    Application.get_env(:ruta_radar, :reports_dir) ||
      Path.join(
        Path.dirname(Application.get_env(:ruta_radar, RutaRadar.Repo)[:database]),
        "reports"
      )
  end

  def path(%Report{file: file}), do: Path.join(dir(), file)

  def filename(%Report{} = report) do
    "rutaradar-#{Calendar.strftime(Local.from_utc(report.from), "%Y%m%d")}-#{Calendar.strftime(Local.from_utc(report.to), "%Y%m%d")}-#{report.id}.zip"
  end

  def delete(%User{} = user, id) do
    case get(user, id) do
      nil ->
        {:error, :not_found}

      report ->
        File.rm(path(report))
        Repo.delete(report)
    end
  end

  def read_entry(%Report{} = report, name) do
    with {:ok, zip} <- File.read(path(report)),
         {:ok, [{_, content}]} <-
           :zip.extract(zip, [:memory, file_list: [String.to_charlist(name)]]) do
      {:ok, content}
    else
      _ -> {:error, :not_found}
    end
  end

  def generate(%User{} = user, params) do
    with {:ok, from, to} <- period(params) do
      wanted = params |> Map.get("target_ids", []) |> List.wrap() |> Enum.map(&to_int/1)
      targets = user |> Targets.list() |> Enum.filter(&(wanted == [] or &1.id in wanted))
      build(user, targets, from, to, params["title"])
    end
  end

  defp build(user, targets, from, to, title) do
    generated_at = DateTime.utc_now() |> DateTime.truncate(:second)
    ids = Enum.map(targets, & &1.id)

    sections =
      Enum.map(targets, fn target ->
        checks = Targets.checks(target.id, from, to)
        %{target: target, checks: checks, verify: Evidence.verify(checks), stats: stats(checks)}
      end)

    connection = Targets.checks(nil, from, to)
    incidents = Targets.incidents_between(ids, from, to)

    evidence =
      [{nil, connection} | Enum.map(sections, &{&1.target.id, &1.checks})]
      |> Enum.flat_map(fn {_id, checks} -> Enum.map(checks, &evidence_line/1) end)
      |> Enum.join("\n")

    incidents_json =
      incidents
      |> Enum.map(fn i ->
        %{
          "id" => i.id,
          "target_id" => i.target_id,
          "kind" => i.kind,
          "started_at" => i.started_at,
          "ended_at" => i.ended_at,
          "checks" => i.checks_count,
          "details" => Incident.details(i)
        }
      end)
      |> Evidence.canonical()

    title = title || default_title(from, to)

    context = %{
      title: title,
      user: user,
      from: from,
      to: to,
      generated_at: generated_at,
      sections: sections,
      connection: %{
        checks: connection,
        verify: Evidence.verify(connection),
        stats: stats(connection)
      },
      incidents: incidents,
      targets: Map.new(targets, &{&1.id, &1}),
      isp: Hayahora.isp_label(Settings.isp()),
      public_ips: public_ips(connection ++ Enum.flat_map(sections, & &1.checks)),
      fixed_routes: Settings.fixed_routes(),
      version: RutaRadar.version()
    }

    html = Html.render(context)
    verify_script = File.read!(Application.app_dir(:ruta_radar, "priv/report/verify.py"))
    readme = File.read!(Application.app_dir(:ruta_radar, "priv/report/LEEME.txt"))

    files = [
      {"informe.html", html},
      {"evidencias.jsonl", evidence},
      {"incidentes.json", incidents_json},
      {"verificar.py", verify_script},
      {"LEEME.txt", readme}
    ]

    manifest =
      Evidence.canonical(%{
        "app" => "RutaRadar #{RutaRadar.version()}",
        "title" => title,
        "from" => from,
        "to" => to,
        "generated_at" => generated_at,
        "files" => Map.new(files, fn {name, content} -> {name, Evidence.sha256(content)} end),
        "chains" =>
          Enum.map(sections, fn s ->
            %{
              "target" => s.target.name,
              "host" => s.target.host,
              "checks" => length(s.checks),
              "first" => s.checks |> List.first() |> then(&(&1 && &1.hash)),
              "last" => s.checks |> List.last() |> then(&(&1 && &1.hash))
            }
          end)
      })

    {tsa_files, tsa_time, tsa_status} =
      case Timestamp.request(manifest, Settings.tsa_url()) do
        {:ok, stamp} ->
          {[{"manifiesto.tsq", stamp.query}, {"manifiesto.tsr", stamp.reply}], stamp.time,
           "Sellado por #{URI.parse(stamp.url).host}"}

        {:error, reason} ->
          {[], nil, "Sin sello de tiempo: #{reason}"}
      end

    entries =
      (files ++ [{"manifiesto.json", manifest}] ++ tsa_files)
      |> Enum.map(fn {name, content} -> {String.to_charlist(name), content} end)

    {:ok, {_, zip}} = :zip.create(~c"informe.zip", entries, [:memory])

    report =
      Repo.insert!(%Report{
        user_id: user.id,
        title: title,
        from: DateTime.truncate(from, :second),
        to: DateTime.truncate(to, :second),
        target_ids: Jason.encode!(ids),
        sha256: Evidence.sha256(zip),
        size: byte_size(zip),
        tsa_time: tsa_time,
        tsa_status: tsa_status,
        checks_count: length(connection) + Enum.sum(Enum.map(sections, &length(&1.checks))),
        incidents_count: Enum.count(incidents, &Incident.confirmed?/1)
      })

    File.mkdir_p!(dir())
    report = report |> Ecto.Changeset.change(file: "report-#{report.id}.zip") |> Repo.update!()
    File.write!(path(report), zip)
    Phoenix.PubSub.broadcast(RutaRadar.PubSub, "#{@topic}:#{user.id}", {:report_ready, report})
    {:ok, report}
  end

  defp evidence_line(%Check{} = check) do
    Jason.encode!(%{
      "target_id" => check.target_id,
      "at" => Evidence.at_string(check.at),
      "status" => check.status,
      "prev_hash" => check.prev_hash,
      "hash" => check.hash,
      "data" => check.data
    })
  end

  def stats(checks) do
    counts = Enum.frequencies_by(checks, & &1.status)
    total = length(checks)
    measured = total - Map.get(counts, "offline", 0)

    %{
      total: total,
      counts: counts,
      ok_percent: if(measured > 0, do: Float.round(Map.get(counts, "ok", 0) * 100 / measured, 2)),
      transitions: transitions(checks)
    }
  end

  defp transitions(checks) do
    checks
    |> Enum.chunk_by(& &1.status)
    |> Enum.map(fn [first | _] = run ->
      last = List.last(run)
      %{status: first.status, from: first.at, to: last.at, count: length(run), hash: first.hash}
    end)
  end

  defp public_ips(checks) do
    checks
    |> Stream.map(&Jason.decode!(&1.data))
    |> Stream.map(&(get_in(&1, ["trace", "ip"]) || get_in(&1, ["connection", "trace", "ip"])))
    |> Stream.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.take(10)
  end

  defp period(%{"from" => %DateTime{} = from, "to" => %DateTime{} = to}),
    do: check_period(from, to)

  defp period(%{"from" => from, "to" => to}) when is_binary(from) and is_binary(to) do
    with {:ok, from_date} <- Date.from_iso8601(from),
         {:ok, to_date} <- Date.from_iso8601(to) do
      check_period(
        Local.to_utc(NaiveDateTime.new!(from_date, ~T[00:00:00])),
        Local.to_utc(NaiveDateTime.new!(to_date, ~T[23:59:59]))
      )
    else
      _ -> {:error, "fechas no válidas"}
    end
  end

  defp period(_), do: {:error, "faltan las fechas"}

  defp check_period(from, to) do
    to = Enum.min([to, DateTime.utc_now()], DateTime)

    cond do
      DateTime.compare(from, to) != :lt ->
        {:error, "la fecha de inicio debe ser anterior al final"}

      DateTime.diff(to, from, :day) > 366 ->
        {:error, "el periodo máximo es de un año"}

      true ->
        {:ok, from, to}
    end
  end

  defp default_title(from, to) do
    "Informe de accesibilidad del #{Calendar.strftime(Local.from_utc(from), "%d/%m/%Y")} al #{Calendar.strftime(Local.from_utc(to), "%d/%m/%Y")}"
  end

  defp to_int(value) when is_integer(value), do: value
  defp to_int(value), do: String.to_integer(to_string(value))
end
