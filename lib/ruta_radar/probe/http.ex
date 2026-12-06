defmodule RutaRadar.Probe.Http do
  @timeout 6_000
  @max_bytes 16_384

  def probe(host, ip, port, path, mode \\ "https", opts \\ []) do
    timeout = opts[:timeout] || @timeout

    case :inet.parse_address(String.to_charlist(ip)) do
      {:ok, address} -> connect(address, host, ip, port, path, mode, timeout)
      _ -> %{"ip" => ip, "tcp" => "invalid", "verdict" => "blocked"}
    end
  end

  defp connect(address, host, ip, port, path, mode, timeout) do
    family = if tuple_size(address) == 8, do: :inet6, else: :inet
    started = now()

    case :gen_tcp.connect(address, port, [:binary, family, active: false, packet: :raw], timeout) do
      {:ok, socket} ->
        result = %{"ip" => ip, "tcp" => "ok", "tcp_ms" => now() - started}

        if mode == "tcp" do
          :gen_tcp.close(socket)
          Map.put(result, "verdict", "ok")
        else
          tls(socket, host, path, result, timeout)
        end

      {:error, reason} ->
        %{
          "ip" => ip,
          "tcp" => error_name(reason),
          "tcp_ms" => now() - started,
          "verdict" => "blocked"
        }
    end
  end

  defp tls(socket, host, path, result, timeout) do
    started = now()

    options = [
      server_name_indication: String.to_charlist(host),
      verify: :verify_peer,
      cacerts: :public_key.cacerts_get(),
      depth: 10,
      customize_hostname_check: [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)],
      alpn_advertised_protocols: ["http/1.1"]
    ]

    case :ssl.connect(socket, options, timeout) do
      {:ok, ssl} ->
        result =
          result
          |> Map.merge(%{"tls" => "ok", "tls_ms" => now() - started})
          |> Map.merge(certificate(ssl))

        http(ssl, host, path, result, timeout)

      {:error, reason} ->
        :gen_tcp.close(socket)
        Map.merge(result, %{"tls" => tls_error(reason), "verdict" => "blocked"})
    end
  end

  defp http(ssl, host, path, result, timeout) do
    started = now()

    request = [
      "GET ",
      path,
      " HTTP/1.1\r\nHost: ",
      host,
      "\r\nUser-Agent: RutaRadar/",
      RutaRadar.version(),
      "\r\nAccept: */*\r\nConnection: close\r\n\r\n"
    ]

    response =
      with :ok <- :ssl.send(ssl, request) do
        read(ssl, "", System.monotonic_time(:millisecond) + timeout)
      end

    :ssl.close(ssl)

    case parse(response) do
      {:ok, status, headers, body} ->
        ray = headers["cf-ray"]

        result
        |> Map.merge(%{
          "status" => status,
          "http_ms" => now() - started,
          "server" => headers["server"],
          "cf_ray" => ray,
          "colo" => ray && ray |> String.split("-") |> List.last(),
          "verdict" => if(status >= 500, do: "origin", else: "ok")
        })
        |> maybe_put("error_code", cloudflare_code(body))

      {:error, reason} ->
        Map.merge(result, %{"http" => reason, "verdict" => "blocked"})
    end
  end

  defp read(ssl, acc, deadline) do
    remaining = deadline - System.monotonic_time(:millisecond)

    cond do
      byte_size(acc) >= @max_bytes ->
        {:ok, acc}

      remaining <= 0 ->
        if acc == "", do: {:error, "timeout"}, else: {:ok, acc}

      headers_done?(acc) and not error_status?(acc) ->
        {:ok, acc}

      true ->
        case :ssl.recv(ssl, 0, remaining) do
          {:ok, data} -> read(ssl, acc <> data, deadline)
          {:error, _} when acc != "" -> {:ok, acc}
          {:error, reason} -> {:error, error_name(reason)}
        end
    end
  end

  defp headers_done?(acc), do: String.contains?(acc, "\r\n\r\n")

  defp error_status?(acc), do: Regex.match?(~r{^HTTP/\d(?:\.\d)? 5\d\d}, acc)

  def parse({:ok, raw}) do
    [head | rest] = String.split(raw, "\r\n\r\n", parts: 2)
    [status_line | lines] = String.split(head, "\r\n")

    case Regex.run(~r|^HTTP/\d(?:\.\d)? (\d{3})|, status_line) do
      [_, code] ->
        headers =
          for line <- lines, [k, v] <- [String.split(line, ":", parts: 2)], into: %{} do
            {String.downcase(String.trim(k)), String.trim(v)}
          end

        {:ok, String.to_integer(code), headers, List.first(rest) || ""}

      _ ->
        {:error, "bad_response"}
    end
  end

  def parse({:error, reason}), do: {:error, reason}

  defp cloudflare_code(body) do
    case Regex.run(~r/error code:?\s*(\d{3,4})/i, body) do
      [_, code] -> code
      _ -> nil
    end
  end

  defp certificate(ssl) do
    with {:ok, der} <- :ssl.peercert(ssl),
         {:OTPCertificate, tbs, _, _} <- :public_key.pkix_decode_cert(der, :otp),
         {:Validity, _, not_after} <- elem(tbs, 5),
         %DateTime{} = expires <- cert_time(not_after) do
      %{"cert_expires" => DateTime.to_iso8601(expires)}
    else
      _ -> %{}
    end
  end

  defp cert_time({:utcTime, chars}) do
    <<yy::binary-size(2), rest::binary>> = to_string(chars)
    year = String.to_integer(yy)
    cert_time({:generalTime, "#{if year >= 50, do: 1900 + year, else: 2000 + year}#{rest}"})
  end

  defp cert_time({:generalTime, chars}) do
    case Regex.run(~r/^(\d{4})(\d\d)(\d\d)(\d\d)(\d\d)(\d\d)Z$/, to_string(chars)) do
      [_ | parts] ->
        [y, m, d, h, mi, s] = Enum.map(parts, &String.to_integer/1)
        DateTime.new!(Date.new!(y, m, d), Time.new!(h, mi, s))

      _ ->
        nil
    end
  end

  defp cert_time(_), do: nil

  def error_name(:timeout), do: "timeout"
  def error_name(:econnrefused), do: "refused"
  def error_name(:econnreset), do: "reset"
  def error_name(:closed), do: "reset"
  def error_name(:ehostunreach), do: "unreachable"
  def error_name(:enetunreach), do: "unreachable"
  def error_name(:nxdomain), do: "nxdomain"
  def error_name(other), do: other |> inspect() |> String.slice(0, 60)

  defp tls_error(:timeout), do: "timeout"
  defp tls_error(:closed), do: "reset"
  defp tls_error({:tls_alert, {alert, _}}), do: "alert:#{alert}"
  defp tls_error(other), do: error_name(other)

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)

  defp now, do: System.monotonic_time(:millisecond)
end
