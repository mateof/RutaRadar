defmodule RutaRadarWeb.Origins do
  def allowed?(%URI{host: nil}), do: false

  def allowed?(%URI{host: host}) do
    host = String.downcase(host)
    local?(host) or host in configured_hosts()
  end

  def configured_hosts do
    public =
      case RutaRadar.Settings.public_url() do
        url when is_binary(url) -> [url |> URI.parse() |> Map.get(:host)]
        _ -> []
      end

    (public ++ Application.get_env(:ruta_radar, :allowed_hosts, []))
    |> Enum.reject(&is_nil/1)
    |> Enum.map(&String.downcase/1)
  end

  def local?(host) do
    cond do
      host in ["localhost", "::1"] -> true
      String.ends_with?(host, ".local") or String.ends_with?(host, ".lan") -> true
      true -> private_ip?(host)
    end
  end

  defp private_ip?(host) do
    case :inet.parse_address(String.to_charlist(String.trim(host, "[]"))) do
      {:ok, {10, _, _, _}} -> true
      {:ok, {127, _, _, _}} -> true
      {:ok, {172, b, _, _}} when b in 16..31 -> true
      {:ok, {192, 168, _, _}} -> true
      {:ok, {169, 254, _, _}} -> true
      {:ok, {100, b, _, _}} when b in 64..127 -> true
      {:ok, {a, _, _, _, _, _, _, _}} when a in 0xFC00..0xFDFF or a in 0xFE80..0xFEBF -> true
      _ -> false
    end
  end
end
