defmodule RutaRadarWeb.Admin.ServerLive do
  use RutaRadarWeb, :live_view

  alias RutaRadar.{Hayahora, Repo, Scheduler, Settings, Telegram}
  alias RutaRadar.Targets.Check

  @impl true
  def mount(_params, _session, socket) do
    {:ok, socket |> assign(page_title: "Servidor", bot: nil) |> load()}
  end

  defp load(socket) do
    form =
      %{}
      |> Settings.change()
      |> Ecto.Changeset.change(%{
        fixed_routes: Settings.fixed_routes_text(),
        interval_seconds: Settings.interval_seconds(),
        retention_days: Settings.retention_days(),
        tsa_url: Settings.tsa_url(),
        isp: Settings.isp(),
        hayahora_enabled: Settings.hayahora_enabled?()
      })
      |> to_form()

    socket
    |> assign(
      form: form,
      token_source: Settings.telegram_token_source(),
      smtp_source: Settings.smtp_source(),
      checks: Repo.aggregate(Check, :count),
      db_size: db_size()
    )
    |> start_async(:bot, fn ->
      if Telegram.enabled?(), do: Telegram.get_me(), else: {:error, :disabled}
    end)
  end

  @impl true
  def handle_event("save", %{"app_settings" => params}, socket) do
    case Settings.save(params) do
      {:ok, _} ->
        Hayahora.refresh()
        {:noreply, socket |> put_flash(:info, "Ajustes del servidor guardados.") |> load()}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  def handle_event("clear", %{"field" => field}, socket)
      when field in ["telegram_token", "smtp_password"] do
    Settings.clear(String.to_existing_atom(field))
    {:noreply, socket |> put_flash(:info, "Borrado.") |> load()}
  end

  def handle_event("run", _params, socket) do
    Scheduler.run_now()
    {:noreply, put_flash(socket, :info, "Ronda de comprobación lanzada.")}
  end

  @impl true
  def handle_async(:bot, {:ok, {:ok, me}}, socket),
    do: {:noreply, assign(socket, bot: {:ok, me["username"]})}

  def handle_async(:bot, {:ok, {:error, :disabled}}, socket),
    do: {:noreply, assign(socket, bot: nil)}

  def handle_async(:bot, _result, socket),
    do: {:noreply, assign(socket, bot: {:error, "El token no funciona"})}

  defp db_size do
    path = Application.get_env(:ruta_radar, RutaRadar.Repo)[:database]

    case path && File.stat(path) do
      {:ok, %{size: size}} -> RutaRadar.Format.bytes(size)
      _ -> "—"
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} active="ajustes" current_user={@current_user} signals={@signals}>
      <.link navigate={~p"/ajustes"} class="text-sm text-base-content/70 hover:underline">← Ajustes</.link>
      <div class="mt-2 flex flex-wrap items-end justify-between gap-3">
        <div>
          <h1 class="text-3xl font-extrabold sm:text-4xl">Servidor</h1>

          <p class="mt-1 text-base-content/70">
            {@checks} comprobaciones guardadas · base de datos de {@db_size} · RutaRadar {RutaRadar.version()}
          </p>
        </div>

        <button type="button" phx-click="run" class="btn btn-sm btn-ghost">
          <.icon name="hero-play" class="size-4" /> Lanzar una ronda ahora
        </button>
      </div>

      <.form for={@form} id="server-form" phx-submit="save" class="mt-8 grid gap-6 lg:grid-cols-2">
        <section class="panel p-5">
          <h2 class="text-xl font-bold">Comprobaciones</h2>

          <.input
            field={@form[:interval_seconds]}
            type="number"
            label="Cada cuántos segundos (60 a 3600)"
            min="60"
            max="3600"
          />
          <.input
            field={@form[:retention_days]}
            type="number"
            label="Días que se guardan las comprobaciones"
            min="7"
            max="3650"
          />
          <.input
            field={@form[:fixed_routes]}
            type="textarea"
            rows="6"
            label="Rutas de control (una IP por línea, con etiqueta opcional)"
          />
          <p class="-mt-2 text-xs text-base-content/60">
            Direcciones de la red de Cloudflare que sirven cualquier dominio suyo. Sirven para demostrar que el servicio funciona por otro camino. Vacía el campo para volver a las de fábrica.
          </p>
        </section>

        <section class="panel p-5">
          <h2 class="text-xl font-bold">Bloqueos y pruebas</h2>

          <.input
            field={@form[:hayahora_enabled]}
            type="checkbox"
            label="Consultar hayahora.futbol cada 10 minutos"
          />
          <.input
            field={@form[:isp]}
            type="select"
            label="Tu operador (para su lista de IP bloqueadas)"
            options={Enum.map(Hayahora.isps(), &{String.capitalize(Hayahora.isp_label(&1)), &1})}
          /> <.input field={@form[:tsa_url]} label="Autoridad de sellado de tiempo (RFC 3161)" />
          <p class="-mt-2 text-xs text-base-content/60">
            Por defecto, FreeTSA (gratuita). Solo se le envía la huella SHA-256 del manifiesto, nunca su contenido.
          </p>
        </section>

        <section class="panel p-5">
          <h2 class="text-xl font-bold">Acceso</h2>

          <.input
            field={@form[:public_url]}
            label="Dirección pública (https)"
            placeholder="https://rutaradar.ejemplo.com"
          />
          <p class="-mt-2 text-xs text-base-content/60">
            Necesaria para las passkeys, los enlaces de invitación y los botones de los avisos.
          </p>
        </section>

        <section class="panel p-5">
          <h2 class="text-xl font-bold">Telegram</h2>

          <p class="text-sm text-base-content/70">
            <%= case @bot do %>
              <% {:ok, name} -> %>
                Bot activo: <a
                  href={"https://t.me/#{name}"}
                  target="_blank"
                  rel="noopener"
                  class="link"
                >@{name}</a>{if @token_source == :env,
                  do: " (token de las variables de entorno)",
                  else: ""}.
              <% {:error, message} -> %>
                <span class="text-error">{message}.</span>
              <% nil -> %>
                Crea un bot con @BotFather y pega aquí su token.
            <% end %>
          </p>

          <.input
            field={@form[:telegram_token]}
            type="password"
            label="Token del bot"
            value=""
            placeholder={if @token_source, do: "Guardado. Escribe para cambiarlo.", else: ""}
            autocomplete="off"
          />
          <button
            :if={@token_source == :web}
            type="button"
            phx-click="clear"
            phx-value-field="telegram_token"
            class="btn btn-ghost btn-xs"
          >Borrar token</button>
        </section>

        <section class="panel p-5 lg:col-span-2">
          <h2 class="text-xl font-bold">Correo saliente (SMTP)</h2>

          <p :if={@smtp_source == :env} class="text-sm text-base-content/70">
            Configurado por variables de entorno; lo que pongas aquí tiene prioridad.
          </p>

          <div class="grid gap-x-4 sm:grid-cols-3">
            <.input field={@form[:smtp_host]} label="Servidor" />
            <.input field={@form[:smtp_port]} type="number" label="Puerto" />
            <.input
              field={@form[:smtp_security]}
              type="select"
              label="Cifrado"
              options={[{"STARTTLS", "starttls"}, {"SSL/TLS", "ssl"}, {"Ninguno", "none"}]}
            /> <.input field={@form[:smtp_username]} label="Usuario" autocomplete="off" />
            <.input
              field={@form[:smtp_password]}
              type="password"
              label="Contraseña"
              value=""
              placeholder="Escribe para cambiarla"
              autocomplete="new-password"
            /> <.input field={@form[:smtp_from]} label="Remitente" />
          </div>
        </section>

        <div class="lg:col-span-2">
          <button type="submit" class="btn btn-primary" phx-disable-with="Guardando…">Guardar ajustes del servidor</button>
        </div>
      </.form>
    </Layouts.app>
    """
  end
end
