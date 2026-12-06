defmodule RutaRadarWeb.SettingsLive do
  use RutaRadarWeb, :live_view

  import RutaRadarWeb.UI

  alias RutaRadar.{Accounts, Emails, Format, Notifier, Settings, Telegram}
  alias RutaRadar.Accounts.User
  alias RutaRadar.Auth.Passkeys
  alias RutaRadar.Telegram.{Chat, Chats}
  alias RutaRadarWeb.Themes

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Chats.subscribe()

    {:ok,
     socket
     |> assign(
       page_title: "Ajustes",
       link: nil,
       passkey_challenge: nil,
       passkey_name: nil,
       passkey_error: nil,
       test_result: nil,
       themes: Themes.all(),
       effects: Themes.effects()
     )
     |> load()}
  end

  defp load(socket) do
    user = Accounts.get_user(socket.assigns.current_user.id)

    assign(socket,
      current_user: user,
      profile: to_form(Accounts.change_profile(user)),
      password: to_form(%{}, as: :password),
      passkeys: Passkeys.list(user),
      chats: Chats.list(user),
      telegram: Telegram.enabled?(),
      email: Emails.configured?(),
      public_url: Settings.public_url()
    )
  end

  @impl true
  def handle_event("save_profile", %{"user" => params}, socket) do
    case Accounts.update_profile(socket.assigns.current_user, params) do
      {:ok, _user} -> {:noreply, socket |> put_flash(:info, "Guardado.") |> load()}
      {:error, changeset} -> {:noreply, assign(socket, profile: to_form(changeset))}
    end
  end

  def handle_event("save_password", %{"password" => params}, socket) do
    case Accounts.change_password(socket.assigns.current_user, params["current"], %{
           "password" => params["new"]
         }) do
      {:ok, _} ->
        {:noreply, socket |> put_flash(:info, "Contraseña cambiada.") |> load()}

      {:error, changeset} ->
        message =
          changeset.errors
          |> Enum.map(fn
            {:current, _} -> "La contraseña actual no coincide."
            {:password, {msg, _}} -> "La nueva contraseña: #{msg}."
          end)
          |> Enum.join(" ")

        {:noreply, put_flash(socket, :error, message)}
    end
  end

  def handle_event("link_telegram", _params, socket) do
    {code, expires_at} = Chats.create_code(socket.assigns.current_user)

    {:noreply,
     assign(socket, link: %{code: code, expires_at: expires_at, url: Telegram.deep_link(code)})}
  end

  def handle_event("revoke_chat", %{"id" => id}, socket) do
    Chats.revoke(socket.assigns.current_user, id)
    {:noreply, load(socket)}
  end

  def handle_event("test", _params, socket) do
    user = socket.assigns.current_user

    {:noreply,
     socket
     |> assign(test_result: :sending)
     |> start_async(:test, fn -> Notifier.send_test(user) end)}
  end

  def handle_event("toggle_status_page", _params, socket) do
    {:ok, _} = Accounts.toggle_status_page(socket.assigns.current_user)
    {:noreply, load(socket)}
  end

  def handle_event("passkey_start", %{"name" => name}, socket) do
    user = socket.assigns.current_user
    name = String.trim(name)
    name = if name == "", do: "Passkey #{length(socket.assigns.passkeys) + 1}", else: name

    case Passkeys.registration_challenge() do
      {:ok, challenge} ->
        {:noreply,
         socket
         |> assign(passkey_challenge: challenge, passkey_name: name, passkey_error: nil)
         |> push_event("passkey:create", %{
           origin: challenge.origin,
           challenge: b64(challenge.bytes),
           rp: %{id: challenge.rp_id, name: "RutaRadar"},
           user: %{
             id: b64(Passkeys.user_handle(user)),
             name: user.username,
             displayName: User.label(user)
           },
           exclude: Enum.map(socket.assigns.passkeys, &b64(&1.credential_id))
         })}

      {:error, reason} ->
        {:noreply, assign(socket, passkey_error: passkey_problem(reason))}
    end
  end

  def handle_event("passkey_finish", params, %{assigns: %{passkey_challenge: challenge}} = socket)
      when not is_nil(challenge) do
    socket = assign(socket, passkey_challenge: nil)

    with {:ok, attestation} <-
           Base.url_decode64(params["attestationObject"] || "", padding: false),
         {:ok, client_data} <- Base.url_decode64(params["clientDataJSON"] || "", padding: false),
         {:ok, passkey} <-
           Passkeys.register(
             socket.assigns.current_user,
             socket.assigns.passkey_name,
             attestation,
             client_data,
             challenge
           ) do
      {:noreply, socket |> put_flash(:info, "Passkey «#{passkey.name}» añadida.") |> load()}
    else
      _ ->
        {:noreply,
         assign(socket, passkey_error: "No se pudo registrar la passkey. Vuelve a intentarlo.")}
    end
  end

  def handle_event("passkey_finish", _params, socket), do: {:noreply, socket}

  def handle_event("passkey_error", %{"message" => message}, socket),
    do: {:noreply, assign(socket, passkey_challenge: nil, passkey_error: message)}

  def handle_event("delete_passkey", %{"id" => id}, socket) do
    Passkeys.delete(socket.assigns.current_user, id)
    {:noreply, socket |> put_flash(:info, "Passkey eliminada.") |> load()}
  end

  @impl true
  def handle_async(:test, {:ok, %{telegram: telegram, email: email}}, socket) do
    sent = Enum.count(telegram, &match?({:ok, _}, &1))
    mail = match?({:ok, _}, email)

    message =
      cond do
        sent == 0 and not mail -> "No se envió nada: vincula Telegram o activa el correo."
        true -> "Enviado: #{sent} chat(s) de Telegram#{if mail, do: " y correo", else: ""}."
      end

    {:noreply, assign(socket, test_result: message)}
  end

  def handle_async(:test, _result, socket),
    do: {:noreply, assign(socket, test_result: "Falló el envío de prueba.")}

  @impl true
  def handle_info({:chat_linked, chat}, socket) do
    if chat.user_id == socket.assigns.current_user.id,
      do:
        {:noreply,
         socket |> assign(link: nil) |> put_flash(:info, "Telegram vinculado.") |> load()},
      else: {:noreply, socket}
  end

  def handle_info({:chat_revoked, _chat}, socket), do: {:noreply, load(socket)}
  def handle_info(_message, socket), do: {:noreply, socket}

  defp b64(bin), do: Base.url_encode64(bin, padding: false)

  defp passkey_problem(:no_public_url),
    do: "Falta la dirección pública con https (la configura un administrador)."

  defp passkey_problem(:insecure),
    do: "Las passkeys necesitan que la dirección pública use https."

  defp passkey_problem(:ip_address), do: "Las passkeys necesitan un nombre de dominio, no una IP."
  defp passkey_problem(other), do: inspect(other)

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} active="ajustes" current_user={@current_user} signals={@signals}>
      <div class="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h1 class="text-3xl font-extrabold sm:text-4xl">Ajustes</h1>
          <p class="mt-1 text-base-content/70">
            Cuenta de {@current_user.username}{if User.admin?(@current_user),
              do: " · administración",
              else: ""}
          </p>
        </div>
        <div :if={User.admin?(@current_user)} class="flex gap-2">
          <.link navigate={~p"/admin/usuarios"} class="btn btn-ghost btn-sm"><.icon
            name="hero-users"
            class="size-4"
          /> Usuarios</.link>
          <.link navigate={~p"/admin/servidor"} class="btn btn-ghost btn-sm"><.icon
            name="hero-server-stack"
            class="size-4"
          /> Servidor</.link>
        </div>
      </div>

      <div class="mt-8 grid gap-6 lg:grid-cols-2">
        <section id="avisos" class="panel p-5 lg:col-span-2">
          <h2 class="text-xl font-bold">Avisos</h2>
          <p class="mt-1 text-sm text-base-content/70">
            Te avisamos cuando un servicio falla dos comprobaciones seguidas, cuando se recupera, cuando vuelve tu conexión y si un certificado está a punto de caducar.
          </p>

          <div class="mt-5 grid gap-6 md:grid-cols-2">
            <div>
              <h3 class="font-bold">Telegram</h3>
              <p :if={!@telegram} class="mt-1 text-sm text-base-content/70">
                El bot no está configurado. {if User.admin?(@current_user),
                  do: "Añade el token en Servidor.",
                  else: "Pídeselo a quien administra RutaRadar."}
              </p>
              <div :if={@telegram}>
                <ul :if={@chats != []} class="mt-2 space-y-1.5">
                  <li :for={chat <- @chats} class="flex items-center justify-between gap-2 text-sm">
                    <span class="flex items-center gap-2"><.lamp status="ok" class="size-2" /> {Chat.label(
                      chat
                    )}</span>
                    <button
                      type="button"
                      phx-click="revoke_chat"
                      phx-value-id={chat.id}
                      class="btn btn-ghost btn-xs"
                    >Desvincular</button>
                  </li>
                </ul>
                <div
                  :if={@link}
                  id="telegram-link"
                  class="mt-3 rounded-field border border-primary/40 bg-primary/8 p-3 text-sm"
                >
                  <a
                    :if={@link.url}
                    href={@link.url}
                    target="_blank"
                    rel="noopener"
                    class="btn btn-primary btn-sm"
                  >
                    <.icon name="hero-paper-airplane" class="size-4" /> Abrir el bot y vincular
                  </a>
                  <p class="mt-2">
                    El enlace es solo para tu cuenta y caduca a las {Format.time(@link.expires_at)}.
                    <span :if={!@link.url}>Envía al bot:
                    <code class="font-bold">/start {@link.code}</code></span>
                  </p>
                </div>
                <button :if={!@link} type="button" phx-click="link_telegram" class="btn btn-sm mt-3">
                  {if @chats == [], do: "Vincular Telegram", else: "Vincular otro chat"}
                </button>
              </div>
            </div>

            <.form for={@profile} id="notify-form" phx-submit="save_profile">
              <h3 class="font-bold">Correo y preferencias</h3>
              <p :if={!@email} class="mt-1 text-sm text-base-content/70">
                El correo saliente no está configurado en el servidor.
              </p>
              <div class="mt-2 space-y-1">
                <.input field={@profile[:email]} type="email" label="Correo" />
                <.input field={@profile[:notify_email]} type="checkbox" label="Avisarme por correo" />
                <.input
                  field={@profile[:notify_telegram]}
                  type="checkbox"
                  label="Avisarme por Telegram"
                />
                <.input
                  field={@profile[:notify_connection]}
                  type="checkbox"
                  label="Avisar cuando vuelva la conexión tras un corte"
                />
              </div>
              <div class="mt-3 flex flex-wrap items-center gap-2">
                <button type="submit" class="btn btn-sm btn-primary">Guardar</button>
                <button
                  type="button"
                  phx-click="test"
                  class="btn btn-sm btn-ghost"
                  disabled={@test_result == :sending}
                >
                  Enviar prueba
                </button>
                <span :if={is_binary(@test_result)} class="text-sm text-base-content/75">{@test_result}</span>
              </div>
            </.form>
          </div>
        </section>

        <section class="panel p-5">
          <h2 class="text-xl font-bold">Perfil</h2>
          <.form for={@profile} id="profile-form" phx-submit="save_profile" class="mt-3">
            <.input field={@profile[:display_name]} label="Nombre visible" />
            <button type="submit" class="btn btn-sm btn-primary">Guardar</button>
          </.form>

          <h3 class="mt-6 font-bold">Cambiar contraseña</h3>
          <.form for={@password} id="password-form" phx-submit="save_password" class="mt-2">
            <.input
              field={@password[:current]}
              type="password"
              label="Actual"
              autocomplete="current-password"
            />
            <.input
              field={@password[:new]}
              type="password"
              label="Nueva (mínimo 10 caracteres)"
              autocomplete="new-password"
            />
            <button type="submit" class="btn btn-sm">Cambiar</button>
          </.form>
        </section>

        <section class="panel p-5">
          <h2 class="text-xl font-bold">Passkeys</h2>
          <p class="mt-1 text-sm text-base-content/70">
            Entra sin contraseña con la huella, la cara o tu gestor de contraseñas.
          </p>
          <ul :if={@passkeys != []} class="mt-3 space-y-2">
            <li
              :for={passkey <- @passkeys}
              id={"passkey-#{passkey.id}"}
              class="flex items-center justify-between gap-2 text-sm"
            >
              <span>
                <span class="font-semibold">{passkey.name}</span>
                <span :if={Passkeys.manager(passkey)} class="chip ml-1">{Passkeys.manager(passkey)}</span>
                <span class="block text-xs text-base-content/60">último uso {Format.relative(
                  passkey.last_used_at
                )}</span>
              </span>
              <button
                type="button"
                phx-click="delete_passkey"
                phx-value-id={passkey.id}
                class="btn btn-ghost btn-xs text-error"
              >Quitar</button>
            </li>
          </ul>
          <form
            id="passkey-form"
            phx-submit="passkey_start"
            phx-hook="PasskeyRegister"
            class="mt-4 flex gap-2"
          >
            <input
              type="text"
              name="name"
              placeholder="Nombre (p. ej. Móvil)"
              class="input input-sm flex-1"
              maxlength="60"
            />
            <button type="submit" class="btn btn-sm btn-primary">Añadir passkey</button>
          </form>
          <p :if={@passkey_error} class="mt-2 text-sm text-error">{@passkey_error}</p>
        </section>

        <section class="panel p-5">
          <h2 class="text-xl font-bold">Página de estado pública</h2>
          <p class="mt-1 text-sm text-base-content/70">
            Una página sin acceso que muestra el estado de los servicios que marques como públicos. Solo nombre y estado, sin direcciones.
          </p>
          <div :if={@current_user.status_slug} class="mt-3">
            <% url = (@public_url || "") <> ~p"/estado/#{@current_user.status_slug}" %>
            <input id="status-url" type="text" readonly value={url} class="input input-sm w-full" />
            <div class="mt-2 flex gap-2">
              <button
                type="button"
                id="copy-status"
                phx-hook="CopyText"
                data-copy={url}
                data-fallback="status-url"
                class="btn btn-sm"
              >
                <span data-label>Copiar enlace</span>
              </button>
              <a
                href={~p"/estado/#{@current_user.status_slug}"}
                target="_blank"
                rel="noopener"
                class="btn btn-sm btn-ghost"
              >Abrir</a>
            </div>
          </div>
          <button
            type="button"
            phx-click="toggle_status_page"
            class={["btn btn-sm mt-3", @current_user.status_slug && "btn-ghost text-error"]}
          >
            {if @current_user.status_slug, do: "Desactivar página", else: "Activar página"}
          </button>
        </section>

        <section class="panel p-5">
          <h2 class="text-xl font-bold">Apariencia</h2>
          <div id="appearance-settings" phx-hook="ThemeOptions" class="mt-3 grid grid-cols-2 gap-2">
            <button
              :for={theme <- @themes}
              type="button"
              data-theme-option={theme.id}
              phx-click={JS.dispatch("phx:set-theme")}
              class="rounded-field border border-base-content/15 p-3 text-left text-sm hover:bg-base-content/5 aria-pressed:border-primary aria-pressed:bg-primary/10"
            >
              <span
                data-theme={theme.preview}
                class="mb-2 flex overflow-hidden rounded-full border border-base-content/20"
              >
                <span class="h-3 flex-1 bg-base-100"></span>
                <span class="h-3 flex-1 bg-primary"></span>
                <span class="h-3 flex-1 bg-success"></span>
                <span class="h-3 flex-1 bg-error"></span>
              </span>
              <span class="block font-bold">{theme.name}</span>
              <span class="block text-xs text-base-content/60">{theme.hint}</span>
            </button>
          </div>
          <h3 class="mt-5 text-sm font-bold">Movimiento</h3>
          <div id="fx-settings" phx-hook="ThemeOptions" class="join mt-2 w-full">
            <button
              :for={fx <- @effects}
              type="button"
              data-fx-option={fx.id}
              phx-click={JS.dispatch("phx:set-fx")}
              class="btn btn-sm join-item flex-1 aria-pressed:btn-primary"
              title={fx.hint}
            >
              {fx.name}
            </button>
          </div>
        </section>
      </div>
    </Layouts.app>
    """
  end
end
