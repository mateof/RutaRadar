import Config

config :ruta_radar, RutaRadarWeb.Endpoint,
  cache_static_manifest: "priv/static/cache_manifest.json"

if System.get_env("FORCE_SSL") == "true" do
  config :ruta_radar, RutaRadarWeb.Endpoint,
    force_ssl: [rewrite_on: [:x_forwarded_proto]],
    exclude: [hosts: ["localhost", "127.0.0.1"]]
end

config :swoosh, api_client: Swoosh.ApiClient.Req

config :swoosh, local: false

config :logger, level: :info
