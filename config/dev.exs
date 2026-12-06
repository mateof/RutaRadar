import Config

config :ruta_radar, RutaRadar.Repo,
  database: Path.expand("../ruta_radar_dev.db", __DIR__),
  pool_size: 5,
  stacktrace: true,
  show_sensitive_data_on_connection_error: true

config :ruta_radar, RutaRadarWeb.Endpoint,
  http: [ip: {0, 0, 0, 0}],
  check_origin: false,
  code_reloader: true,
  debug_errors: true,
  secret_key_base: "cJs5UPJhKSAPJzMBSl6vGMUEuBzuJhmsTy9VYlkDbr8kyBTppWu750P3ekGXynol",
  watchers: [
    esbuild: {Esbuild, :install_and_run, [:ruta_radar, ~w(--sourcemap=inline --watch)]},
    tailwind: {Tailwind, :install_and_run, [:ruta_radar, ~w(--watch)]}
  ]

config :ruta_radar, RutaRadarWeb.Endpoint,
  live_reload: [
    web_console_logger: true,
    patterns: [
      ~r"priv/static/(?!uploads/).*\.(js|css|png|jpeg|jpg|gif|svg)$"E,
      ~r"priv/gettext/.*\.po$"E,
      ~r"lib/ruta_radar_web/router\.ex$"E,
      ~r"lib/ruta_radar_web/(controllers|live|components)/.*\.(ex|heex)$"E
    ]
  ]

config :ruta_radar, dev_routes: true

config :logger, :default_formatter, format: "[$level] $message\n"

config :phoenix, :stacktrace_depth, 20

config :phoenix, :plug_init_mode, :runtime

config :phoenix_live_view,
  debug_heex_annotations: true,
  debug_attributes: true,
  enable_expensive_runtime_checks: true

config :swoosh, :api_client, false
