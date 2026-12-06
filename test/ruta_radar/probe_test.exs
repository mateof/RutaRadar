defmodule RutaRadar.ProbeTest do
  use ExUnit.Case, async: false

  alias RutaRadar.Hayahora
  alias RutaRadar.Probe.{Dns, Http, Trace}

  describe "HTTP responses" do
    test "status and headers are parsed" do
      raw = "HTTP/1.1 403 Forbidden\r\nServer: cloudflare\r\nCF-RAY: 8f1-MAD\r\n\r\n"

      assert {:ok, 403, %{"server" => "cloudflare", "cf-ray" => "8f1-MAD"}, ""} =
               Http.parse({:ok, raw})
    end

    test "garbage is not a response" do
      assert Http.parse({:ok, "hola"}) == {:error, "bad_response"}
    end
  end

  describe "TCP probes against this machine" do
    test "an open port is reported as reachable" do
      {:ok, listener} = :gen_tcp.listen(0, [:binary, active: false, ip: {127, 0, 0, 1}])
      {:ok, port} = :inet.port(listener)
      assert %{"verdict" => "ok"} = Http.probe("localhost", "127.0.0.1", port, "/", "tcp")
      :gen_tcp.close(listener)
    end

    test "a closed port is reported as refused" do
      {:ok, listener} = :gen_tcp.listen(0, [:binary, active: false, ip: {127, 0, 0, 1}])
      {:ok, port} = :inet.port(listener)
      :gen_tcp.close(listener)

      assert %{"tcp" => "refused", "verdict" => "blocked"} =
               Http.probe("localhost", "127.0.0.1", port, "/", "tcp")
    end

    test "a TLS handshake cut by the other side is reported as blocked" do
      {:ok, listener} = :gen_tcp.listen(0, [:binary, active: false, ip: {127, 0, 0, 1}])
      {:ok, port} = :inet.port(listener)

      Task.start(fn ->
        {:ok, socket} = :gen_tcp.accept(listener)
        :gen_tcp.close(socket)
      end)

      assert %{"tcp" => "ok", "verdict" => "blocked"} =
               Http.probe("example.com", "127.0.0.1", port, "/", "https")

      :gen_tcp.close(listener)
    end
  end

  describe "DNS summary" do
    test "matching answers are ok" do
      summary = Dns.summarize(%{"system" => {:ok, ["1.1.1.1"]}, "google" => {:ok, ["1.1.1.1"]}})
      assert summary["state"] == "ok"
    end

    test "the system failing while DoH answers is a block" do
      summary = Dns.summarize(%{"system" => {:error, "nxdomain"}, "google" => {:ok, ["1.1.1.1"]}})
      assert {summary["state"], summary["ips"]} == {"blocked", ["1.1.1.1"]}
    end

    test "a private answer from the system resolver is tampering" do
      summary = Dns.summarize(%{"system" => {:ok, ["127.0.0.1"]}, "google" => {:ok, ["1.1.1.1"]}})
      assert summary["state"] == "tampered"
    end

    test "DoH answers are read from the JSON API" do
      Req.Test.stub(Dns, fn conn ->
        Req.Test.json(conn, %{
          "Status" => 0,
          "Answer" => [%{"type" => 5, "data" => "x."}, %{"type" => 1, "data" => "188.114.96.5"}]
        })
      end)

      assert Dns.doh("https://dns.example/resolve", "musica.example.com") ==
               {:ok, ["188.114.96.5"]}
    end
  end

  test "hayahora lists are parsed into a set of addresses" do
    assert Hayahora.parse("188.114.96.5\n188.114.97.5\nbasura\n") ==
             MapSet.new(["188.114.96.5", "188.114.97.5"])
  end

  test "the last hop that answered is taken from tracepath output" do
    output =
      " 1?: [LOCALHOST]  pmtu 1500\n 1:  192.168.1.1  0.5ms\n 2:  198.51.100.17  3.1ms\n 3:  no reply\n"

    assert Trace.last_hop(%{"output" => output}) == "198.51.100.17"
  end
end
