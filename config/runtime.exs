import Config

if System.get_env("PHX_SERVER") do
  config :ruta_radar, RutaRadarWeb.Endpoint, server: true
end

config :ruta_radar, RutaRadarWeb.Endpoint,
  http: [port: String.to_integer(System.get_env("PORT", "4000"))]

env_int = fn name, default ->
  case System.get_env(name) do
    nil -> default
    "" -> default
    value -> String.to_integer(value)
  end
end

env_list = fn name ->
  name |> System.get_env("") |> String.split([",", " "], trim: true)
end

config :ruta_radar,
  metrics_token: System.get_env("METRICS_TOKEN"),
  allowed_hosts: env_list.("PHX_ALLOWED_HOSTS"),
  admin_credentials:
    (case System.get_env("ADMIN_PASSWORD") do
       pass when is_binary(pass) and pass != "" ->
         [
           username:
             case System.get_env("ADMIN_USERNAME") do
               user when is_binary(user) and user != "" -> user
               _ -> "admin"
             end,
           password: pass
         ]

       _ ->
         nil
     end)

if config_env() != :test do
  smtp_port = env_int.("SMTP_PORT", 587)

  config :ruta_radar, :env_defaults,
    public_url: System.get_env("PUBLIC_URL"),
    interval_seconds: env_int.("CHECK_INTERVAL_SECONDS", nil),
    retention_days: env_int.("RETENTION_DAYS", nil),
    tsa_url: System.get_env("TSA_URL"),
    isp: System.get_env("ISP"),
    hayahora_enabled: System.get_env("HAYAHORA") != "false",
    telegram_token: System.get_env("TELEGRAM_BOT_TOKEN"),
    smtp: [
      host: System.get_env("SMTP_HOST"),
      port: smtp_port,
      security:
        if(System.get_env("SMTP_SSL") == "true" or smtp_port == 465, do: "ssl", else: "starttls"),
      username: System.get_env("SMTP_USERNAME"),
      password: System.get_env("SMTP_PASSWORD"),
      from: System.get_env("SMTP_FROM"),
      from_name: System.get_env("SMTP_FROM_NAME")
    ]
end

if config_env() == :prod do
  database_path =
    System.get_env("DATABASE_PATH") ||
      raise """
      environment variable DATABASE_PATH is missing.
      For example: /data/ruta_radar.db
      """

  config :ruta_radar, RutaRadar.Repo,
    database: database_path,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "5")

  secret_key_base =
    case System.get_env("SECRET_KEY_BASE") do
      value when is_binary(value) and value != "" ->
        value

      _ ->
        path = Path.join(Path.dirname(database_path), ".secret_key_base")

        case File.read(path) do
          {:ok, stored} when byte_size(stored) >= 64 ->
            String.trim(stored)

          _ ->
            generated = 48 |> :crypto.strong_rand_bytes() |> Base.encode64()
            File.mkdir_p!(Path.dirname(path))
            File.write!(path, generated)
            File.chmod!(path, 0o600)
            generated
        end
    end

  config :ruta_radar,
    encryption_key:
      Enum.find(
        [System.get_env("ENCRYPTION_KEY"), secret_key_base],
        &(is_binary(&1) and &1 != "")
      )

  config :ruta_radar, RutaRadarWeb.Endpoint,
    url: [
      host: System.get_env("PHX_HOST") || "localhost",
      port: env_int.("PHX_URL_PORT", 80),
      scheme: System.get_env("PHX_URL_SCHEME", "http")
    ],
    check_origin:
      (case System.get_env("PHX_CHECK_ORIGIN") do
         "false" -> false
         nil -> {RutaRadarWeb.Origins, :allowed?, []}
         "" -> {RutaRadarWeb.Origins, :allowed?, []}
         list -> String.split(list, [",", " "], trim: true)
       end),
    http: [ip: {0, 0, 0, 0, 0, 0, 0, 0}],
    secret_key_base: secret_key_base
end
