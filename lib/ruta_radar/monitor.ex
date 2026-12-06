defmodule RutaRadar.Monitor do
  alias RutaRadar.{Hayahora, Recorder, Routes, Settings, Targets}
  alias RutaRadar.Probe.{Baseline, Classifier, Dns, Http}
  alias RutaRadar.Targets.Target

  require Logger

  @max_own_ips 4
  @concurrency 4

  def round do
    baseline = Baseline.run()
    Recorder.record_connection(baseline)

    if baseline["online"] do
      Targets.list_enabled()
      |> Task.async_stream(&check(&1, baseline),
        max_concurrency: @concurrency,
        timeout: 90_000,
        on_timeout: :kill_task
      )
      |> Stream.run()
    end

    :ok
  end

  def check_now(%Target{} = target) do
    if Application.get_env(:ruta_radar, :live_checks, true),
      do: start_check(target),
      else: :skipped
  end

  defp start_check(target) do
    Targets.broadcast(target, {:checking, target.id})

    Task.Supervisor.start_child(RutaRadar.TaskSupervisor, fn ->
      baseline = Baseline.run()

      if baseline["online"] do
        check(target, baseline)
      else
        Recorder.record_connection(baseline)
        Targets.broadcast(target, {:checked, target.id})
      end
    end)
  end

  def check(%Target{} = target, baseline) do
    {status, reason, data} = probe(target, baseline)
    Recorder.record(target, status, reason, data)
  rescue
    e ->
      Logger.error("Check #{target.id} failed: " <> Exception.format(:error, e, __STACKTRACE__))
      Targets.broadcast(target, {:checked, target.id})
      :error
  end

  def probe(%Target{} = target, baseline) do
    dns = resolve(target.host)

    own =
      dns["ips"] |> Enum.take(@max_own_ips) |> Enum.map(&%{ip: &1, label: "DNS", source: "dns"})

    fixed =
      if target.fixed_routes and target.mode == "https" and dns["ips"] != [] do
        Settings.fixed_routes()
        |> Enum.reject(&(&1.ip in dns["ips"]))
        |> Enum.map(&Map.put(&1, :source, "fixed"))
      else
        []
      end

    routes =
      (own ++ fixed)
      |> Task.async_stream(
        fn route ->
          target.host
          |> Http.probe(route.ip, target.port, target.path, target.mode)
          |> Map.merge(%{
            "source" => route.source,
            "label" => route.label,
            "hayahora" => Hayahora.blocked?(route.ip)
          })
        end,
        max_concurrency: 8,
        timeout: 30_000,
        on_timeout: :kill_task
      )
      |> Enum.zip(own ++ fixed)
      |> Enum.map(fn
        {{:ok, result}, _} ->
          result

        {_, route} ->
          %{
            "ip" => route.ip,
            "source" => route.source,
            "label" => route.label,
            "tcp" => "timeout",
            "verdict" => "blocked"
          }
      end)

    {status, reason} = Classifier.classify(baseline, dns, routes)
    hayahora = Hayahora.status()

    data = %{
      "target" => %{
        "name" => target.name,
        "host" => target.host,
        "port" => target.port,
        "path" => target.path,
        "mode" => target.mode
      },
      "connection" => Map.take(baseline, ["online", "probes", "trace"]),
      "dns" => dns,
      "routes" => routes,
      "reason" => reason,
      "hayahora" => %{
        "enabled" => hayahora.enabled,
        "isp" => hayahora.isp,
        "listed" => routes |> Enum.filter(& &1["hayahora"]) |> Enum.map(& &1["ip"]),
        "blocked_ips" => MapSet.size(hayahora.ips),
        "fetched_at" => hayahora.fetched_at && DateTime.to_iso8601(hayahora.fetched_at)
      },
      "app" => "RutaRadar #{RutaRadar.version()}"
    }

    {status, reason, data}
  end

  defp resolve(host) do
    case :inet.parse_strict_address(String.to_charlist(host)) do
      {:ok, _} ->
        %{"state" => "ok", "ips" => [host], "system" => %{"ips" => [host]}, "doh" => %{}}

      _ ->
        Dns.resolve(host)
    end
  end

  def private_target?(%Target{host: host}), do: Routes.private_ip?(host)
end
