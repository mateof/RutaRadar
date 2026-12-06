defmodule RutaRadarWeb.Endpoint do
  use Phoenix.Endpoint, otp_app: :ruta_radar

  @session_options [
    store: :cookie,
    key: "_ruta_radar_key",
    signing_salt: "pR7wKe2v",
    encryption_salt: "nH4tYc9s",
    same_site: "Lax",
    max_age: 30 * 86_400,
    http_only: true
  ]

  socket "/live", Phoenix.LiveView.Socket,
    websocket: [connect_info: [session: @session_options]],
    longpoll: [connect_info: [session: @session_options]]

  plug RutaRadarWeb.Plugs.Health
  plug RutaRadarWeb.Plugs.Metrics

  plug Plug.Static,
    at: "/",
    from: :ruta_radar,
    gzip: not code_reloading?,
    only: RutaRadarWeb.static_paths(),
    raise_on_missing_only: code_reloading?

  if code_reloading? do
    socket "/phoenix/live_reload/socket", Phoenix.LiveReloader.Socket
    plug Phoenix.LiveReloader
    plug Phoenix.CodeReloader
    plug Phoenix.Ecto.CheckRepoStatus, otp_app: :ruta_radar
  end

  plug Plug.RequestId
  plug Plug.Telemetry, event_prefix: [:phoenix, :endpoint]

  plug Plug.Parsers,
    parsers: [:urlencoded, :multipart, :json],
    pass: ["*/*"],
    json_decoder: Phoenix.json_library()

  plug Plug.MethodOverride
  plug Plug.Head
  plug Plug.Session, @session_options
  plug RutaRadarWeb.Router
end
