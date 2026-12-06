defmodule RutaRadar.TimestampTest do
  use ExUnit.Case, async: true

  alias RutaRadar.Timestamp

  @digest :crypto.hash(:sha256, "manifiesto")

  defp reply(status, time \\ "20261206101500Z") do
    status_info = <<0x30, 3, 0x02, 1, status>>
    token = <<0x30, byte_size(time) + 2, 0x18, byte_size(time)>> <> time
    body = status_info <> token
    <<0x30, byte_size(body)>> <> body
  end

  test "the request is a DER sequence with version 1" do
    assert <<0x30, _len, 0x02, 0x01, 0x01, _::binary>> =
             Timestamp.build_request(@digest, <<1, 2>>)
  end

  test "the request carries the SHA-256 digest" do
    assert :binary.match(Timestamp.build_request(@digest, <<1, 2>>), @digest) != :nomatch
  end

  test "a nonce with the high bit set is kept positive" do
    request = Timestamp.build_request(@digest, <<0xFF, 0x01>>)
    assert :binary.match(request, <<0x02, 0x03, 0x00, 0xFF, 0x01>>) != :nomatch
  end

  test "the status of a reply is read from PKIStatusInfo" do
    assert Timestamp.status(reply(0)) == {:ok, 0}
  end

  test "a malformed reply has no status" do
    assert Timestamp.status("not der") == :error
  end

  test "the generation time is taken from the token" do
    assert Timestamp.gen_time(reply(0)) == "20261206101500Z"
  end

  test "a granted reply from the TSA is accepted" do
    Req.Test.stub(Timestamp, &Plug.Conn.send_resp(&1, 200, reply(0)))
    assert {:ok, %{time: "20261206101500Z"}} = Timestamp.request("x", "https://tsa.example/tsr")
  end

  test "a rejected reply from the TSA is reported" do
    Req.Test.stub(Timestamp, &Plug.Conn.send_resp(&1, 200, reply(2)))
    assert {:error, message} = Timestamp.request("x", "https://tsa.example/tsr")
    assert message =~ "rechazó"
  end
end
