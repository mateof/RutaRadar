defmodule RutaRadarWeb.MetricsTest do
  use RutaRadarWeb.ConnCase, async: false

  import RutaRadar.Fixtures

  setup do
    previous = Application.get_env(:ruta_radar, :metrics_token)
    on_exit(fn -> Application.put_env(:ruta_radar, :metrics_token, previous) end)
    :ok
  end

  test "without a token the endpoint does not exist", %{conn: conn} do
    :ok = Application.put_env(:ruta_radar, :metrics_token, nil)
    assert conn |> get("/metrics") |> response(404)
  end

  test "a wrong token is refused", %{conn: conn} do
    :ok = Application.put_env(:ruta_radar, :metrics_token, "secreto-largo")

    assert conn
           |> put_req_header("authorization", "Bearer otro")
           |> get("/metrics")
           |> response(401)
  end

  test "the right token returns one gauge per service", %{conn: conn} do
    :ok = Application.put_env(:ruta_radar, :metrics_token, "secreto-largo")
    target_fixture(user_fixture(%{username: "ana"}), %{"name" => "Fotos"})

    body =
      conn
      |> put_req_header("authorization", "Bearer secreto-largo")
      |> get("/metrics")
      |> response(200)

    assert body =~ ~s(rutaradar_target_up{target="Fotos",host="musica.example.com",user="ana"} 0)
  end
end
