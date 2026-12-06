defmodule RutaRadar.Evidence do
  @genesis String.duplicate("0", 64)

  def genesis, do: @genesis

  def canonical(term), do: term |> order() |> Jason.encode!()

  defp order(%DateTime{} = dt), do: DateTime.to_iso8601(dt)

  defp order(map) when is_map(map) do
    map
    |> Enum.map(fn {k, v} -> {to_string(k), order(v)} end)
    |> Enum.reject(fn {_k, v} -> is_nil(v) end)
    |> Enum.sort_by(&elem(&1, 0))
    |> Jason.OrderedObject.new()
  end

  defp order(list) when is_list(list), do: Enum.map(list, &order/1)
  defp order(other), do: other

  def at_string(%DateTime{} = at), do: DateTime.to_iso8601(at)

  def link(prev_hash, %DateTime{} = at, status, data_json) do
    :crypto.hash(:sha256, [prev_hash, "|", at_string(at), "|", status, "|", data_json])
    |> Base.encode16(case: :lower)
  end

  def verify(rows) do
    rows
    |> Enum.reduce_while({:ok, nil, 0}, fn row, {:ok, prev, count} ->
      expected_prev = prev || row.prev_hash
      computed = link(row.prev_hash, row.at, row.status, row.data)

      cond do
        row.prev_hash != expected_prev -> {:halt, {:error, {:broken_link, row.id}}}
        computed != row.hash -> {:halt, {:error, {:bad_hash, row.id}}}
        true -> {:cont, {:ok, row.hash, count + 1}}
      end
    end)
    |> case do
      {:ok, head, count} -> {:ok, head, count}
      error -> error
    end
  end

  def sha256(data), do: :crypto.hash(:sha256, data) |> Base.encode16(case: :lower)
end
