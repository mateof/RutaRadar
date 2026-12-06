defmodule RutaRadar.Probe.Baseline do
  @references [{"1.1.1.1", 443}, {"8.8.8.8", 443}, {"9.9.9.9", 443}]
  @timeout 4_000

  def run do
    probes =
      @references
      |> Task.async_stream(&connect/1, timeout: @timeout + 1_000, on_timeout: :kill_task)
      |> Enum.zip(@references)
      |> Enum.map(fn
        {{:ok, result}, _} -> result
        {_, {ip, _}} -> %{"ip" => ip, "tcp" => "timeout"}
      end)

    online = Enum.any?(probes, &(&1["tcp"] == "ok"))

    %{"online" => online, "probes" => probes}
    |> then(&if(online, do: Map.put(&1, "trace", trace()), else: &1))
  end

  defp connect({ip, port}) do
    {:ok, address} = :inet.parse_address(String.to_charlist(ip))
    started = System.monotonic_time(:millisecond)

    case :gen_tcp.connect(address, port, [:binary, active: false], @timeout) do
      {:ok, socket} ->
        :gen_tcp.close(socket)
        %{"ip" => ip, "tcp" => "ok", "tcp_ms" => System.monotonic_time(:millisecond) - started}

      {:error, reason} ->
        %{"ip" => ip, "tcp" => RutaRadar.Probe.Http.error_name(reason)}
    end
  end

  def trace do
    case Req.get("https://1.1.1.1/cdn-cgi/trace",
           retry: false,
           receive_timeout: @timeout,
           connect_options: [timeout: @timeout],
           plug: Application.get_env(:ruta_radar, :trace_plug)
         ) do
      {:ok, %{status: 200, body: body}} when is_binary(body) ->
        fields =
          for line <- String.split(body, "\n"),
              [k, v] <- [String.split(line, "=", parts: 2)],
              k in ["ip", "loc", "colo", "warp"],
              into: %{},
              do: {k, v}

        fields

      _ ->
        nil
    end
  rescue
    _ -> nil
  end
end
