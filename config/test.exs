import Config

config :ruta_radar, RutaRadar.Repo,
  database: Path.expand("../ruta_radar_test.db", __DIR__),
  pool_size: 5,
  pool: Ecto.Adapters.SQL.Sandbox,
  default_transaction_mode: :immediate,
  busy_timeout: 10_000

config :ruta_radar, RutaRadarWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "bvXZnp4bsgmHkWVKhxtt671n0sH23DiEMwaIqFKdxfsdTR7J5XCiczOFRmTxX5uK",
  server: false

config :ruta_radar, RutaRadar.Mailer, adapter: Swoosh.Adapters.Test

config :swoosh, :api_client, false

config :logger, level: :warning

config :phoenix, :plug_init_mode, :runtime

config :phoenix_live_view,
  enable_expensive_runtime_checks: true

config :phoenix,
  sort_verified_routes_query_params: true

config :ruta_radar,
  start_workers: false,
  settings_cache: false,
  telegram_http: false,
  notifications_async: false,
  live_checks: false,
  traces: false,
  mail_enabled: false,
  reports_dir: Path.expand("../tmp/test-reports", __DIR__),
  doh_plug: {Req.Test, RutaRadar.Probe.Dns},
  trace_plug: {Req.Test, RutaRadar.Probe.Baseline},
  hayahora_plug: {Req.Test, RutaRadar.Hayahora},
  tsa_plug: {Req.Test, RutaRadar.Timestamp}
