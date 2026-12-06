defmodule RutaRadar.Probe.Dns do
  alias RutaRadar.Probe.Http
  alias RutaRadar.Routes

  @timeout 5_000

  @doh [
    {"cloudflare", "https://1.1.1.1/dns-query"},
    {"google", "https://dns.google/resolve"}
  ]

  def resolve(host) do
    tasks = [
      Task.async(fn -> {"system", system(host)} end)
      | Enum.map(@doh, fn {name, url} -> Task.async(fn -> {name, doh(url, host)} end) end)
    ]

    results =
      tasks
      |> Task.yield_many(@timeout + 1_000)
      |> Enum.map(fn
        {_task, {:ok, value}} -> value
        {task, nil} -> Task.shutdown(task, :brutal_kill) && {"?", {:error, "timeout"}}
        {_task, _} -> {"?", {:error, "crash"}}
      end)
      |> Map.new()

    summarize(results)
  end

  def summarize(results) do
    system = Map.get(results, "system", {:error, "timeout"})
    doh = Map.drop(results, ["system", "?"])
    doh_ips = doh |> Map.values() |> Enum.flat_map(&ips/1) |> Enum.uniq()
    system_ips = ips(system)

    %{
      "system" => encode(system),
      "doh" => Map.new(doh, fn {name, value} -> {name, encode(value)} end),
      "ips" => if(system_ips != [], do: system_ips, else: doh_ips),
      "state" => state(system_ips, system, doh_ips)
    }
  end

  defp state(system_ips, _system, doh_ips) when system_ips != [] do
    cond do
      Enum.any?(system_ips, &Routes.private_ip?/1) and doh_ips != [] ->
        "tampered"

      doh_ips != [] and MapSet.disjoint?(MapSet.new(system_ips), MapSet.new(doh_ips)) ->
        "divergent"

      true ->
        "ok"
    end
  end

  defp state([], _system, doh_ips) when doh_ips != [], do: "blocked"
  defp state([], _system, _doh_ips), do: "failed"

  defp ips({:ok, list}), do: list
  defp ips(_), do: []

  defp encode({:ok, list}), do: %{"ips" => list}
  defp encode({:error, reason}), do: %{"error" => to_string(reason)}

  def system(host) do
    task =
      Task.async(fn ->
        case :inet.getaddrs(String.to_charlist(host), :inet) do
          {:ok, addresses} ->
            {:ok, addresses |> Enum.map(&to_string(:inet.ntoa(&1))) |> Enum.uniq() |> Enum.sort()}

          {:error, reason} ->
            {:error, Http.error_name(reason)}
        end
      end)

    case Task.yield(task, @timeout) || Task.shutdown(task, :brutal_kill) do
      {:ok, result} -> result
      _ -> {:error, "timeout"}
    end
  end

  def doh(url, host) do
    case Req.get(url,
           params: [name: host, type: "A"],
           headers: [accept: "application/dns-json"],
           retry: false,
           receive_timeout: @timeout,
           connect_options: [timeout: @timeout],
           plug: Application.get_env(:ruta_radar, :doh_plug)
         ) do
      {:ok, %{status: 200, body: body}} ->
        body = if is_binary(body), do: Jason.decode!(body), else: body

        case body do
          %{"Status" => 0, "Answer" => answers} ->
            {:ok,
             for(%{"type" => 1, "data" => ip} <- answers, do: ip) |> Enum.uniq() |> Enum.sort()}

          %{"Status" => 3} ->
            {:error, "nxdomain"}

          %{"Status" => 0} ->
            {:ok, []}

          _ ->
            {:error, "bad_response"}
        end

      {:ok, %{status: status}} ->
        {:error, "http_#{status}"}

      {:error, %{reason: reason}} ->
        {:error, Http.error_name(reason)}

      {:error, reason} ->
        {:error, Http.error_name(reason)}
    end
  rescue
    _ -> {:error, "bad_response"}
  end
end
