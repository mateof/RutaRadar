import Config

config :ruta_radar,
  ecto_repos: [RutaRadar.Repo],
  generators: [timestamp_type: :utc_datetime],
  encryption_key: "dev-only-encryption-key-change-me"

config :ruta_radar, RutaRadarWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: RutaRadarWeb.ErrorHTML, json: RutaRadarWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: RutaRadar.PubSub,
  live_view: [signing_salt: "mYfxlMAC"]

config :ruta_radar, RutaRadar.Mailer, adapter: Swoosh.Adapters.Local

config :esbuild,
  version: "0.25.4",
  ruta_radar: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

config :tailwind,
  version: "4.1.12",
  ruta_radar: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__)
  ]

config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

config :phoenix, :json_library, Jason

import_config "#{config_env()}.exs"
