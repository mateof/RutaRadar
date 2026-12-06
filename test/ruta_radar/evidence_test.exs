defmodule RutaRadar.EvidenceTest do
  use ExUnit.Case, async: true

  alias RutaRadar.Evidence

  defp chain(statuses) do
    {rows, _} =
      statuses
      |> Enum.with_index(1)
      |> Enum.map_reduce(Evidence.genesis(), fn {status, id}, prev ->
        at = DateTime.add(~U[2026-12-06 10:00:00.000000Z], id * 120)
        data = Evidence.canonical(%{"n" => id})
        hash = Evidence.link(prev, at, status, data)
        {%{id: id, at: at, status: status, data: data, prev_hash: prev, hash: hash}, hash}
      end)

    rows
  end

  test "canonical JSON sorts keys at every level" do
    assert Evidence.canonical(%{"b" => 1, "a" => %{"z" => 1, "c" => 2}}) ==
             ~s({"a":{"c":2,"z":1},"b":1})
  end

  test "canonical JSON drops null values" do
    assert Evidence.canonical(%{"a" => nil, "b" => 1}) == ~s({"b":1})
  end

  test "an untouched chain verifies and returns its head" do
    rows = chain(~w(ok ok blocked ok))
    assert Evidence.verify(rows) == {:ok, List.last(rows).hash, 4}
  end

  test "changing the data of one check breaks its hash" do
    [a, b, c] = chain(~w(ok blocked ok))
    assert Evidence.verify([a, %{b | data: ~s({"n":99})}, c]) == {:error, {:bad_hash, 2}}
  end

  test "changing the status of one check breaks its hash" do
    [a, b, c] = chain(~w(ok blocked ok))
    assert Evidence.verify([a, %{b | status: "ok"}, c]) == {:error, {:bad_hash, 2}}
  end

  test "removing a check breaks the link of the next one" do
    [a, _b, c] = chain(~w(ok blocked ok))
    assert Evidence.verify([a, c]) == {:error, {:broken_link, 3}}
  end

  test "a chain may start in the middle, as in a report for a period" do
    [_a, b, c] = chain(~w(ok blocked ok))
    assert {:ok, _, 2} = Evidence.verify([b, c])
  end
end
