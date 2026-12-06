defmodule RutaRadar.Timestamp do
  @sha256_oid <<0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x01>>

  def request(data, url) do
    digest = :crypto.hash(:sha256, data)
    query = build_request(digest, :crypto.strong_rand_bytes(8))

    case Req.post(url,
           body: query,
           headers: [
             content_type: "application/timestamp-query",
             accept: "application/timestamp-reply"
           ],
           retry: false,
           receive_timeout: 20_000,
           decode_body: false,
           plug: Application.get_env(:ruta_radar, :tsa_plug)
         ) do
      {:ok, %{status: 200, body: reply}} when is_binary(reply) ->
        case status(reply) do
          {:ok, granted} when granted in [0, 1] ->
            {:ok, %{query: query, reply: reply, time: gen_time(reply), url: url}}

          {:ok, other} ->
            {:error, "la TSA rechazó la petición (estado #{other})"}

          :error ->
            {:error, "respuesta no válida de la TSA"}
        end

      {:ok, %{status: status}} ->
        {:error, "la TSA respondió HTTP #{status}"}

      {:error, reason} ->
        {:error, "no se pudo contactar con la TSA (#{inspect(reason)})"}
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  def build_request(digest, nonce) do
    algorithm = der(0x30, der(0x06, @sha256_oid) <> <<0x05, 0x00>>)
    imprint = der(0x30, algorithm <> der(0x04, digest))
    nonce = der(0x02, positive(nonce))
    der(0x30, der(0x02, <<1>>) <> imprint <> nonce <> der(0x01, <<0xFF>>))
  end

  def status(reply) do
    with {:ok, 0x30, response, _} <- tlv(reply),
         {:ok, 0x30, status_info, _} <- tlv(response),
         {:ok, 0x02, value, _} <- tlv(status_info) do
      {:ok, :binary.decode_unsigned(value)}
    else
      _ -> :error
    end
  end

  def gen_time(reply) do
    case Regex.run(~r/\x18[\x0f-\x18](\d{14}(?:\.\d{1,6})?Z)/, reply) do
      [_, time] -> time
      _ -> nil
    end
  end

  defp positive(<<high, _::binary>> = bytes) when high >= 0x80, do: <<0>> <> bytes
  defp positive(bytes), do: bytes

  defp der(tag, content), do: <<tag>> <> length_bytes(byte_size(content)) <> content

  defp length_bytes(n) when n < 0x80, do: <<n>>
  defp length_bytes(n) when n < 0x100, do: <<0x81, n>>
  defp length_bytes(n), do: <<0x82, n::16>>

  def tlv(<<tag, 0x82, len::16, rest::binary>>), do: split(tag, len, rest)
  def tlv(<<tag, 0x81, len, rest::binary>>), do: split(tag, len, rest)
  def tlv(<<tag, 0x83, len::24, rest::binary>>), do: split(tag, len, rest)
  def tlv(<<tag, len, rest::binary>>) when len < 0x80, do: split(tag, len, rest)
  def tlv(_), do: :error

  defp split(tag, len, rest) when byte_size(rest) >= len do
    <<content::binary-size(^len), tail::binary>> = rest
    {:ok, tag, content, tail}
  end

  defp split(_tag, _len, _rest), do: :error
end
