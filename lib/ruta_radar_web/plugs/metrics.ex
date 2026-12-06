defmodule RutaRadarWeb.Plugs.Metrics do
  import Plug.Conn

  alias RutaRadar.{Hayahora, Repo, Targets}
  alias RutaRadar.Probe.Classifier
  alias RutaRadar.Targets.{Check, Target}

  def init(opts), do: opts

  def call(%Plug.Conn{request_path: "/metrics"} = conn, _opts) do
    token = Application.get_env(:ruta_radar, :metrics_token)

    cond do
      token in [nil, ""] ->
        conn |> send_resp(404, "") |> halt()

      authorized?(conn, token) ->
        conn
        |> put_resp_content_type("text/plain; version=0.0.4")
        |> send_resp(200, render())
        |> halt()

      true ->
        conn |> send_resp(401, "") |> halt()
    end
  end

  def call(conn, _opts), do: conn

  defp authorized?(conn, token) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> given] -> Plug.Crypto.secure_compare(given, token)
      _ -> false
    end
  end

  def render do
    targets = Repo.all(Target) |> Repo.preload(:user)
    connection = Targets.latest_connection_check()

    lines =
      [
        "# HELP rutaradar_target_up 1 si el servicio responde por sus rutas del DNS",
        "# TYPE rutaradar_target_up gauge"
      ] ++
        Enum.map(
          targets,
          &"rutaradar_target_up{#{labels(&1)}} #{if &1.last_status == "ok", do: 1, else: 0}"
        ) ++
        [
          "# HELP rutaradar_target_status Estado actual de cada servicio",
          "# TYPE rutaradar_target_status gauge"
        ] ++
        for target <- targets, status <- Classifier.statuses() do
          "rutaradar_target_status{#{labels(target)},status=\"#{status}\"} #{if target.last_status == status, do: 1, else: 0}"
        end ++
        [
          "# HELP rutaradar_connection_up 1 si la conexión a Internet responde",
          "# TYPE rutaradar_connection_up gauge",
          "rutaradar_connection_up #{if connection && connection.status == "ok", do: 1, else: 0}",
          "# HELP rutaradar_hayahora_blocked_ips IP bloqueadas según hayahora.futbol",
          "# TYPE rutaradar_hayahora_blocked_ips gauge",
          "rutaradar_hayahora_blocked_ips #{MapSet.size(Hayahora.status().ips)}",
          "# HELP rutaradar_checks_total Comprobaciones guardadas",
          "# TYPE rutaradar_checks_total gauge",
          "rutaradar_checks_total #{Repo.aggregate(Check, :count)}"
        ]

    Enum.join(lines, "\n") <> "\n"
  end

  defp labels(%Target{} = target) do
    ~s(target="#{escape(target.name)}",host="#{escape(target.host)}",user="#{escape(target.user.username)}")
  end

  defp escape(value),
    do: value |> to_string() |> String.replace("\\", "\\\\") |> String.replace("\"", "\\\"")
end
