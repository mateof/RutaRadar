defmodule RutaRadar.Settings do
  alias RutaRadar.Repo
  alias RutaRadar.Settings.AppSettings

  @cache {__MODULE__, :current}
  @topic "settings"

  def subscribe, do: Phoenix.PubSub.subscribe(RutaRadar.PubSub, @topic)

  def get do
    if Application.get_env(:ruta_radar, :settings_cache, true), do: cached(), else: load()
  end

  defp load, do: Repo.one(AppSettings) || %AppSettings{}

  defp cached do
    case :persistent_term.get(@cache, nil) do
      nil ->
        settings = load()
        :persistent_term.put(@cache, settings)
        settings

      settings ->
        settings
    end
  end

  def change(attrs \\ %{}), do: AppSettings.changeset(get(), attrs)

  def save(attrs, keep_secrets \\ true) do
    current = Repo.one(AppSettings) || %AppSettings{}
    attrs = if keep_secrets, do: drop_blank_secrets(attrs), else: attrs

    with {:ok, settings} <- current |> AppSettings.changeset(attrs) |> Repo.insert_or_update() do
      invalidate()
      Phoenix.PubSub.broadcast(RutaRadar.PubSub, @topic, {:settings_saved, settings})
      {:ok, settings}
    end
  end

  def clear(field) when field in [:telegram_token, :smtp_password] do
    save(%{to_string(field) => ""}, false)
  end

  def invalidate, do: :persistent_term.erase(@cache)

  defp drop_blank_secrets(attrs) do
    Enum.reduce(["telegram_token", "smtp_password"], attrs, fn key, acc ->
      if Map.get(acc, key) in [nil, ""], do: Map.delete(acc, key), else: acc
    end)
  end

  def public_url, do: :public_url |> value(env(:public_url)) |> normalize_url()

  defp normalize_url(nil), do: nil

  defp normalize_url(url) do
    case url |> String.trim() |> String.trim_trailing("/") do
      "" -> nil
      "http://" <> _ = full -> full
      "https://" <> _ = full -> full
      bare -> "https://" <> bare
    end
  end

  def interval_seconds, do: value(:interval_seconds, env(:interval_seconds)) || 120

  def retention_days, do: value(:retention_days, env(:retention_days)) || 365

  def tsa_url, do: value(:tsa_url, env(:tsa_url)) || "https://freetsa.org/tsr"

  def isp, do: value(:isp, env(:isp)) || "any"

  def hayahora_enabled? do
    case get().hayahora_enabled do
      nil -> env(:hayahora_enabled) != false
      value -> value
    end
  end

  def fixed_routes do
    case get().fixed_routes do
      nil -> RutaRadar.Routes.defaults()
      text -> for {:ok, route} <- RutaRadar.Routes.parse(text), do: route
    end
  end

  def fixed_routes_text do
    get().fixed_routes ||
      Enum.map_join(RutaRadar.Routes.defaults(), "\n", &"#{&1.ip} #{&1.label}")
  end

  def telegram_token, do: value(:telegram_token, env(:telegram_token))

  def telegram_token_source, do: source(:telegram_token)

  def smtp do
    s = get()
    e = env(:smtp) || []

    %{
      host: s.smtp_host || e[:host],
      port: s.smtp_port || e[:port] || 587,
      security: s.smtp_security || e[:security] || "starttls",
      username: s.smtp_username || e[:username],
      password: s.smtp_password || e[:password],
      from: s.smtp_from || e[:from] || s.smtp_username || e[:username],
      from_name: s.smtp_from_name || e[:from_name] || "RutaRadar"
    }
  end

  def smtp_source,
    do: if(get().smtp_host, do: :web, else: if((env(:smtp) || [])[:host], do: :env))

  def smtp_configured?, do: is_binary(smtp().host) and smtp().host != ""

  def mailer_options do
    smtp = smtp()

    if smtp_configured?() do
      tls_options = [
        verify: :verify_peer,
        cacerts: :public_key.cacerts_get(),
        server_name_indication: String.to_charlist(smtp.host),
        depth: 99,
        customize_hostname_check: [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)]
      ]

      ssl = smtp.security == "ssl"

      [
        adapter: Swoosh.Adapters.SMTP,
        relay: smtp.host,
        port: smtp.port,
        username: smtp.username,
        password: smtp.password,
        auth: if(smtp.username, do: :always, else: :never),
        ssl: ssl,
        sockopts: if(ssl, do: tls_options, else: []),
        tls: if(smtp.security == "starttls", do: :always, else: :never),
        tls_options: tls_options,
        retries: 1,
        no_mx_lookups: true
      ]
    else
      []
    end
  end

  defp value(field, fallback), do: Map.get(get(), field) || fallback

  defp source(field) do
    cond do
      Map.get(get(), field) -> :web
      env(field) -> :env
      true -> nil
    end
  end

  defp env(key) do
    case Application.get_env(:ruta_radar, :env_defaults, [])[key] do
      "" -> nil
      value -> value
    end
  end
end
