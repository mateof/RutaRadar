defmodule RutaRadar.Routes do
  @defaults [
    {"104.16.0.1", "Cloudflare 104.16.x"},
    {"104.21.0.1", "Cloudflare 104.21.x"},
    {"172.67.128.1", "Cloudflare 172.67.x"},
    {"162.159.128.1", "Cloudflare 162.159.x"},
    {"188.114.96.1", "Cloudflare 188.114.96.x"},
    {"188.114.97.1", "Cloudflare 188.114.97.x"}
  ]

  def defaults, do: Enum.map(@defaults, fn {ip, label} -> %{ip: ip, label: label} end)

  def parse(nil), do: []

  def parse(text) when is_binary(text) do
    text
    |> String.split(["\n", ",", ";"], trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == "" or String.starts_with?(&1, "#")))
    |> Enum.map(&parse_line/1)
  end

  defp parse_line(line) do
    [ip | rest] = String.split(line, ~r/\s+/, parts: 2)

    case :inet.parse_strict_address(String.to_charlist(ip)) do
      {:ok, address} ->
        {:ok, %{ip: :inet.ntoa(address) |> to_string(), label: List.first(rest) || ip}}

      _ ->
        {:error, ip}
    end
  end

  def private_ip?(ip) when is_binary(ip) do
    case :inet.parse_address(String.to_charlist(ip)) do
      {:ok, {10, _, _, _}} -> true
      {:ok, {127, _, _, _}} -> true
      {:ok, {0, _, _, _}} -> true
      {:ok, {172, b, _, _}} when b in 16..31 -> true
      {:ok, {192, 168, _, _}} -> true
      {:ok, {169, 254, _, _}} -> true
      {:ok, {100, b, _, _}} when b in 64..127 -> true
      {:ok, {a, _, _, _, _, _, _, _}} when a in 0xFC00..0xFDFF or a in 0xFE80..0xFEBF -> true
      {:ok, {0, 0, 0, 0, 0, 0, 0, _}} -> true
      _ -> false
    end
  end
end
