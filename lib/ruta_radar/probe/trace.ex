defmodule RutaRadar.Probe.Trace do
  @timeout 45_000

  def run(ip) do
    executable = System.find_executable("tracepath")

    cond do
      is_nil(executable) ->
        %{"ip" => ip, "error" => "tracepath no está instalado"}

      not valid_ip?(ip) ->
        %{"ip" => ip, "error" => "dirección no válida"}

      true ->
        task =
          Task.async(fn ->
            System.cmd(executable, ["-n", "-m", "20", ip], stderr_to_stdout: true)
          end)

        case Task.yield(task, @timeout) || Task.shutdown(task, :brutal_kill) do
          {:ok, {output, _code}} -> %{"ip" => ip, "output" => String.slice(output, 0, 6_000)}
          _ -> %{"ip" => ip, "error" => "sin respuesta en #{div(@timeout, 1000)} s"}
        end
    end
  end

  def last_hop(%{"output" => output}) do
    output
    |> String.split("\n")
    |> Enum.flat_map(fn line ->
      case Regex.run(~r/^\s*\d+[?:]?:\s+(\d{1,3}(?:\.\d{1,3}){3})/, line) do
        [_, hop] -> [hop]
        _ -> []
      end
    end)
    |> List.last()
  end

  def last_hop(_), do: nil

  defp valid_ip?(ip), do: match?({:ok, _}, :inet.parse_strict_address(String.to_charlist(ip)))
end
