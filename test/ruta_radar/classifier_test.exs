defmodule RutaRadar.ClassifierTest do
  use ExUnit.Case, async: true

  import RutaRadar.Fixtures, only: [route: 2, route: 3]

  alias RutaRadar.Probe.Classifier

  @online %{"online" => true}
  @dns %{"state" => "ok"}

  defp status(routes, baseline \\ @online, dns \\ @dns),
    do: Classifier.classify(baseline, dns, routes) |> elem(0)

  test "every own route answering is ok" do
    assert status([route("188.114.96.5", "ok"), route("188.114.97.5", "ok")]) == "ok"
  end

  test "own routes cut while a control route answers is a route block" do
    routes = [route("188.114.96.5", "blocked"), route("104.16.0.1", "ok", "fixed")]
    assert status(routes) == "blocked"
  end

  test "the block reason names the cut address and the one that works" do
    routes = [route("188.114.96.5", "blocked"), route("104.16.0.1", "ok", "fixed")]
    {_, reason} = Classifier.classify(@online, @dns, routes)
    assert reason =~ "188.114.96.5" and reason =~ "104.16.0.1"
  end

  test "some own routes failing is a partial block" do
    assert status([route("188.114.96.5", "blocked"), route("188.114.97.5", "ok")]) == "partial"
  end

  test "reaching the network but getting a server error is the service being down" do
    assert status([route("188.114.96.5", "origin")]) == "origin_down"
  end

  test "nothing answering, controls included, is down" do
    routes = [route("188.114.96.5", "blocked"), route("104.16.0.1", "blocked", "fixed")]
    assert status(routes) == "down"
  end

  test "without control routes a full cut is down, not a block" do
    assert status([route("10.0.0.1", "blocked")]) == "down"
  end

  test "no internet wins over everything else" do
    assert status([route("188.114.96.5", "ok")], %{"online" => false}) == "offline"
  end

  test "the system resolver failing while DoH works is a DNS block" do
    assert status([], @online, %{"state" => "blocked"}) == "dns_blocked"
  end

  test "a private answer from the system resolver is a DNS block" do
    assert status([route("1.2.3.4", "ok")], @online, %{"state" => "tampered"}) == "dns_blocked"
  end

  test "no resolver at all is a DNS error" do
    assert status([], @online, %{"state" => "failed"}) == "dns_error"
  end

  test "bad statuses are the ones that open incidents" do
    assert Enum.filter(Classifier.statuses(), &Classifier.bad?/1) |> Enum.sort() ==
             Enum.sort(~w(blocked partial down origin_down dns_blocked dns_error))
  end
end
