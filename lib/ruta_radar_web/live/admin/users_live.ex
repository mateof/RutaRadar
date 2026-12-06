defmodule RutaRadarWeb.Admin.UsersLive do
  use RutaRadarWeb, :live_view

  import RutaRadarWeb.UI

  alias RutaRadar.{Accounts, Format, Settings}
  alias RutaRadar.Accounts.User

  @impl true
  def mount(_params, _session, socket) do
    {:ok, socket |> assign(page_title: "Usuarios", new_link: nil) |> load()}
  end

  defp load(socket) do
    assign(socket,
      users: Accounts.list_users(),
      invitations: Accounts.list_invitations(),
      invite_form: to_form(%{"note" => "", "role" => "user"}, as: :invite)
    )
  end

  @impl true
  def handle_event("invite", %{"invite" => params}, socket) do
    {token, _invitation} = Accounts.create_invitation(socket.assigns.current_user, params)
    url = (Settings.public_url() || "") <> ~p"/invitacion/#{token}"
    {:noreply, socket |> load() |> assign(new_link: url)}
  end

  def handle_event("revoke_invite", %{"id" => id}, socket) do
    Accounts.revoke_invitation(id)
    {:noreply, load(socket)}
  end

  def handle_event("set", %{"id" => id} = params, socket) do
    user = Accounts.get_user(String.to_integer(id))
    attrs = Map.take(params, ["role", "active"])

    case user && Accounts.admin_update(socket.assigns.current_user, user, attrs) do
      {:ok, _} ->
        {:noreply, load(socket)}

      {:error, :self} ->
        {:noreply, put_flash(socket, :error, "No puedes cambiar tu propia cuenta desde aquí.")}

      {:error, :last_admin} ->
        {:noreply,
         put_flash(socket, :error, "Tiene que quedar al menos un administrador activo.")}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("delete", %{"id" => id}, socket) do
    user = Accounts.get_user(String.to_integer(id))

    case user && Accounts.delete_user(socket.assigns.current_user, user) do
      {:ok, _} ->
        {:noreply, socket |> put_flash(:info, "Usuario borrado con sus servicios.") |> load()}

      {:error, :self} ->
        {:noreply, put_flash(socket, :error, "No puedes borrarte a ti mismo.")}

      {:error, :last_admin} ->
        {:noreply, put_flash(socket, :error, "Tiene que quedar al menos un administrador.")}

      _ ->
        {:noreply, socket}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} active="ajustes" current_user={@current_user} signals={@signals}>
      <.link navigate={~p"/ajustes"} class="text-sm text-base-content/70 hover:underline">← Ajustes</.link>
      <h1 class="mt-2 text-3xl font-extrabold sm:text-4xl">Usuarios</h1>

      <p class="mt-1 max-w-prose text-base-content/70">
        Cada persona tiene sus propios servicios, avisos e informes. Solo se entra por invitación.
      </p>

      <section class="panel mt-8 p-5">
        <h2 class="text-xl font-bold">Invitar</h2>

        <.form
          for={@invite_form}
          id="invite-form"
          phx-submit="invite"
          class="mt-3 flex flex-wrap items-end gap-3"
        >
          <div class="min-w-56 flex-1">
            <.input field={@invite_form[:note]} label="Para quién (nota)" placeholder="p. ej. Ana" />
          </div>

          <div class="w-40">
            <.input
              field={@invite_form[:role]}
              type="select"
              label="Rol"
              options={[{"Usuario", "user"}, {"Administrador", "admin"}]}
            />
          </div>
          <button type="submit" class="btn btn-primary mb-3">Crear enlace</button>
        </.form>

        <div
          :if={@new_link}
          id="invite-link"
          class="rounded-field border border-primary/40 bg-primary/8 p-3"
        >
          <p class="text-sm font-semibold">
            Enlace de un solo uso, válido {Accounts.invite_days()} días. Solo se muestra ahora:
          </p>

          <input
            id="invite-url"
            type="text"
            readonly
            value={@new_link}
            class="input input-sm mt-2 w-full"
          />
          <button
            type="button"
            id="copy-invite"
            phx-hook="CopyText"
            data-copy={@new_link}
            data-fallback="invite-url"
            class="btn btn-sm mt-2"
          >
            <span data-label>Copiar enlace</span>
          </button>

          <p :if={!String.starts_with?(@new_link, "http")} class="mt-2 text-xs text-warning">
            Configura la dirección pública en Servidor para que el enlace sea completo.
          </p>
        </div>

        <h3 :if={@invitations != []} class="mt-6 font-bold">Invitaciones</h3>

        <ul class="mt-2 divide-y divide-base-content/10 text-sm">
          <li
            :for={inv <- @invitations}
            class="flex flex-wrap items-center justify-between gap-2 py-2"
          >
            <span>
              {if inv.note in [nil, ""], do: "Sin nota", else: inv.note}
              <span class="text-base-content/60">· {if inv.role == "admin",
                do: "administrador",
                else: "usuario"} · creada {Format.datetime(inv.inserted_at)}</span>
            </span>
            <span :if={inv.used_by} class="chip tone-ok">usada por {inv.used_by.username}</span>
            <span
              :if={!inv.used_at and DateTime.compare(inv.expires_at, DateTime.utc_now()) == :lt}
              class="chip"
            >caducada</span>
            <button
              :if={!inv.used_at and DateTime.compare(inv.expires_at, DateTime.utc_now()) == :gt}
              type="button"
              phx-click="revoke_invite"
              phx-value-id={inv.id}
              class="btn btn-ghost btn-xs"
            >
              Anular
            </button>
          </li>
        </ul>
      </section>

      <section class="mt-8">
        <h2 class="text-xl font-bold">Cuentas</h2>

        <div class="mt-3 overflow-x-auto">
          <table class="table">
            <thead>
              <tr>
                <th>Usuario</th>

                <th>Rol</th>

                <th>Último acceso</th>

                <th>Estado</th>

                <th></th>
              </tr>
            </thead>

            <tbody>
              <tr :for={user <- @users} id={"user-#{user.id}"}>
                <td>
                  <span class="font-semibold">{user.username}</span>
                  <span :if={user.display_name} class="block text-xs text-base-content/60">{user.display_name}</span>
                </td>

                <td>
                  <button
                    :if={user.id != @current_user.id}
                    type="button"
                    phx-click="set"
                    phx-value-id={user.id}
                    phx-value-role={if User.admin?(user), do: "user", else: "admin"}
                    class="btn btn-ghost btn-xs"
                    title="Cambiar rol"
                  >
                    {if User.admin?(user), do: "Administrador", else: "Usuario"}
                  </button>

                  <span :if={user.id == @current_user.id}>{if User.admin?(user),
                    do: "Administrador",
                    else: "Usuario"} (tú)</span>
                </td>

                <td class="whitespace-nowrap">{Format.relative(user.last_login_at)}</td>

                <td>
                  <button
                    :if={user.id != @current_user.id}
                    type="button"
                    phx-click="set"
                    phx-value-id={user.id}
                    phx-value-active={to_string(!user.active)}
                    class={["btn btn-xs", if(user.active, do: "btn-ghost", else: "btn-warning")]}
                  >
                    {if user.active, do: "Activa", else: "Desactivada"}
                  </button>
                </td>

                <td class="text-right">
                  <button
                    :if={user.id != @current_user.id}
                    type="button"
                    phx-click={open_dialog("delete-user-#{user.id}")}
                    class="btn btn-ghost btn-xs text-error"
                  >
                    Borrar
                  </button>

                  <.confirm_dialog
                    :if={user.id != @current_user.id}
                    id={"delete-user-#{user.id}"}
                    title={"¿Borrar a #{user.username}?"}
                    confirm="Borrar"
                    on_confirm={JS.push("delete", value: %{id: user.id})}
                  >
                    Se borran su cuenta, sus servicios, su historial y sus informes. No se puede deshacer.
                  </.confirm_dialog>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </section>
    </Layouts.app>
    """
  end
end
