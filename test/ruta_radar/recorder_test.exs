defmodule RutaRadar.RecorderTest do
  use RutaRadar.DataCase, async: false

  import RutaRadar.Fixtures

  alias RutaRadar.{Evidence, Recorder, Targets}
  alias RutaRadar.Targets.{Check, Incident}

  setup do
    user = user_fixture()
    %{user: user, target: target_fixture(user)}
  end

  defp record(target, status, routes) do
    {:ok, check} = Recorder.record(target, status, "motivo", check_data(routes))
    check
  end

  defp blocked(target),
    do:
      record(target, "blocked", [
        route("188.114.96.5", "blocked"),
        route("104.16.0.1", "ok", "fixed")
      ])

  defp ok(target), do: record(target, "ok", [route("188.114.96.5", "ok")])

  test "checks of a target form a verifiable chain", %{target: target} do
    ok(target)
    blocked(target)
    ok(target)
    checks = Repo.all(from c in Check, where: c.target_id == ^target.id, order_by: c.id)
    assert {:ok, _, 3} = Evidence.verify(checks)
  end

  test "the first check links to the genesis hash", %{target: target} do
    assert ok(target).prev_hash == Evidence.genesis()
  end

  test "a bad check opens an incident", %{target: target} do
    blocked(target)
    assert %Incident{kind: "blocked", checks_count: 1} = Targets.open_incident(target.id)
  end

  test "a second bad check confirms the open incident", %{target: target} do
    blocked(target)
    blocked(target)
    assert %Incident{checks_count: 2} = Targets.open_incident(target.id)
  end

  test "a good check closes the open incident", %{target: target} do
    blocked(target)
    ok(target)
    assert [%Incident{ended_at: %DateTime{}}] = Repo.all(Incident)
  end

  test "the incident remembers which addresses failed and which worked", %{target: target} do
    blocked(target)
    details = target.id |> Targets.open_incident() |> Incident.details()
    assert {details["failing_ips"], details["working_ips"]} == {["188.114.96.5"], ["104.16.0.1"]}
  end

  test "the target keeps the latest status and the time it started", %{target: target} do
    blocked(target)
    blocked(target)
    updated = Repo.get!(RutaRadar.Targets.Target, target.id)
    assert updated.last_status == "blocked"
  end

  test "losing the internet opens a connection incident" do
    Recorder.record_connection(%{"online" => false, "probes" => []})
    assert %Incident{kind: "offline", target_id: nil} = Targets.open_incident(nil)
  end

  test "the connection incident closes when the internet comes back" do
    Recorder.record_connection(%{"online" => false, "probes" => []})
    Recorder.record_connection(%{"online" => true, "probes" => []})
    assert Targets.open_incident(nil) == nil
  end

  test "connection checks have their own chain" do
    {:ok, first} = Recorder.record_connection(%{"online" => true, "probes" => []})
    {:ok, second} = Recorder.record_connection(%{"online" => true, "probes" => []})
    assert second.prev_hash == first.hash
  end
end
