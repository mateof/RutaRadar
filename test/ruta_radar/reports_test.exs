defmodule RutaRadar.ReportsTest do
  use RutaRadar.DataCase, async: false

  import RutaRadar.Fixtures

  alias RutaRadar.{Evidence, Recorder, Reports, Timestamp}

  setup do
    Req.Test.stub(Timestamp, fn conn ->
      body = <<0x30, 0x14, 0x30, 3, 0x02, 1, 0, 0x30, 0x0D, 0x18, 0x0F>> <> "20261206101500Z"
      Plug.Conn.send_resp(conn, 200, body)
    end)

    user = user_fixture()
    target = target_fixture(user)
    {:ok, _} = Recorder.record(target, "ok", "bien", check_data([route("188.114.96.5", "ok")]))

    {:ok, _} =
      Recorder.record(target, "blocked", "mal", check_data([route("188.114.96.5", "blocked")]))

    {:ok, _} =
      Recorder.record(target, "blocked", "mal", check_data([route("188.114.96.5", "blocked")]))

    on_exit(fn -> File.rm_rf(Reports.dir()) end)

    params = %{
      "target_ids" => [target.id],
      "from" => DateTime.add(DateTime.utc_now(), -3600),
      "to" => DateTime.add(DateTime.utc_now(), 60)
    }

    {:ok, report} = Reports.generate(user, params)
    {:ok, files} = report |> Reports.path() |> File.read!() |> :zip.unzip([:memory])
    files = Map.new(files, fn {name, content} -> {to_string(name), content} end)

    %{user: user, report: report, files: files}
  end

  test "the package contains the report, the evidence, the manifest and the timestamp", %{
    files: files
  } do
    assert Map.keys(files) |> Enum.sort() ==
             ~w(LEEME.txt evidencias.jsonl incidentes.json informe.html manifiesto.json manifiesto.tsq manifiesto.tsr verificar.py)
  end

  test "the manifest lists the hash of every file", %{files: files} do
    manifest = Jason.decode!(files["manifiesto.json"])

    assert Enum.all?(manifest["files"], fn {name, hash} ->
             Evidence.sha256(files[name]) == hash
           end)
  end

  test "every evidence line keeps the exact data that was hashed", %{files: files} do
    rows =
      files["evidencias.jsonl"]
      |> String.split("\n", trim: true)
      |> Enum.map(&Jason.decode!/1)
      |> Enum.filter(& &1["target_id"])

    assert Enum.all?(rows, fn row ->
             {:ok, at, _} = DateTime.from_iso8601(row["at"])
             Evidence.link(row["prev_hash"], at, row["status"], row["data"]) == row["hash"]
           end)
  end

  test "the stored report records the timestamp time", %{report: report} do
    assert report.tsa_time == "20261206101500Z"
  end

  test "the report counts the confirmed incident", %{report: report} do
    assert report.incidents_count == 1
  end

  test "the readable report names the diagnosis", %{files: files} do
    assert files["informe.html"] =~ "Ruta bloqueada"
  end

  test "another user cannot see the report", %{report: report} do
    assert Reports.get(user_fixture(), report.id) == nil
  end

  test "a period that ends before it starts is refused", %{user: user} do
    assert Reports.generate(user, %{"from" => "2026-12-06", "to" => "2026-12-01"}) ==
             {:error, "la fecha de inicio debe ser anterior al final"}
  end
end
