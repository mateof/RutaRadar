defmodule RutaRadarWeb.SessionHTML do
  use RutaRadarWeb, :html

  attr :title, :string, required: true
  attr :subtitle, :string, default: nil
  slot :inner_block, required: true

  def shell(assigns) do
    ~H"""
    <main class="grid min-h-screen place-items-center px-4 py-10">
      <div class="reveal w-full max-w-sm">
        <div class="mb-7">
          <span class="plate text-xl">RutaRadar</span>
          <h1 class="mt-5 text-3xl font-extrabold">{@title}</h1>
          <p :if={@subtitle} class="mt-1 text-base-content/70">{@subtitle}</p>
        </div>
        <div class="panel p-6">
          {render_slot(@inner_block)}
        </div>
      </div>
    </main>
    """
  end

  attr :error, :string, default: nil

  def error_box(assigns) do
    ~H"""
    <div
      :if={@error}
      id="form-error"
      role="alert"
      class="mb-4 flex items-start gap-2 rounded-field bg-error/12 p-3 text-sm text-error"
    >
      <.icon name="hero-exclamation-triangle-mini" class="mt-0.5 size-4 shrink-0" />
      <span>{@error}</span>
    </div>
    """
  end

  def new(assigns) do
    ~H"""
    <.shell title="Entrar" subtitle="Vigila si tus servicios se ven desde fuera.">
      <.error_box error={@error} />

      <div
        :if={@passkey_origin}
        id="passkey-login"
        class="hidden"
        data-origin={@passkey_origin}
        data-return-to={@return_to}
        data-options-url={~p"/login/passkey/options"}
        data-verify-url={~p"/login/passkey"}
      >
        <button type="button" id="passkey-button" class="btn btn-primary w-full">
          <.icon name="hero-finger-print" class="size-5" /> Entrar con passkey
        </button>
        <p id="passkey-status" class="mt-2 hidden text-center text-sm text-error"></p>
        <div class="divider my-5 text-xs text-base-content/60">o con contraseña</div>
      </div>

      <p
        :if={@passkey_origin}
        id="passkey-elsewhere"
        class="mb-4 hidden rounded-field bg-info/10 p-3 text-sm"
      >
        Las passkeys solo funcionan desde <a
          href={@passkey_origin <> "/login"}
          class="link font-semibold"
        >{@passkey_origin}</a>.
      </p>

      <form id="login-form" action={~p"/login"} method="post" class="space-y-3">
        <input type="hidden" name="_csrf_token" value={get_csrf_token()} />
        <input type="hidden" name="return_to" value={@return_to} />
        <label class="block">
          <span class="mb-1 block text-sm font-semibold">Usuario</span>
          <input
            type="text"
            name="username"
            value={@username}
            autocomplete="username webauthn"
            autocapitalize="none"
            required
            class="input w-full"
          />
        </label>
        <label class="block">
          <span class="mb-1 block text-sm font-semibold">Contraseña</span>
          <input
            type="password"
            name="password"
            autocomplete="current-password"
            required
            class="input w-full"
          />
        </label>
        <button
          type="submit"
          class={["btn w-full", if(@passkey_origin, do: "btn-ghost", else: "btn-primary")]}
        >
          Entrar
        </button>
      </form>
    </.shell>
    """
  end

  def setup(assigns) do
    ~H"""
    <.shell
      title="Primer arranque"
      subtitle="Crea la cuenta de administración. Después podrás invitar a más personas."
    >
      <.error_box error={@error} />
      <.account_form
        action={~p"/setup"}
        values={@values}
        errors={@errors}
        submit="Crear administrador"
      />
    </.shell>
    """
  end

  def invitation(assigns) do
    ~H"""
    <.shell title="Te han invitado" subtitle={@subtitle}>
      <.error_box error={@error} />
      <.account_form
        :if={@valid}
        action={~p"/invitacion/#{@token}"}
        values={@values}
        errors={@errors}
        submit="Crear mi cuenta"
      />
      <.link :if={!@valid} navigate={~p"/login"} class="btn btn-ghost w-full">Ir a entrar</.link>
    </.shell>
    """
  end

  attr :action, :string, required: true
  attr :values, :map, required: true
  attr :errors, :map, required: true
  attr :submit, :string, required: true

  def account_form(assigns) do
    ~H"""
    <form id="account-form" action={@action} method="post" class="space-y-3">
      <input type="hidden" name="_csrf_token" value={get_csrf_token()} />
      <.field
        name="username"
        label="Usuario"
        value={@values["username"]}
        errors={@errors[:username]}
        autocomplete="username"
        hint="Minúsculas, números, punto o guion."
      />
      <.field
        name="display_name"
        label="Nombre visible"
        value={@values["display_name"]}
        errors={@errors[:display_name]}
        autocomplete="name"
      />
      <.field
        name="email"
        type="email"
        label="Correo para avisos (opcional)"
        value={@values["email"]}
        errors={@errors[:email]}
        autocomplete="email"
      />
      <.field
        name="password"
        type="password"
        label="Contraseña"
        value=""
        errors={@errors[:password]}
        autocomplete="new-password"
        hint="Al menos 10 caracteres."
      />
      <button type="submit" class="btn btn-primary w-full">{@submit}</button>
    </form>
    """
  end

  attr :name, :string, required: true
  attr :label, :string, required: true
  attr :value, :string, default: nil
  attr :type, :string, default: "text"
  attr :errors, :list, default: nil
  attr :hint, :string, default: nil
  attr :autocomplete, :string, default: "off"

  def field(assigns) do
    ~H"""
    <label class="block">
      <span class="mb-1 block text-sm font-semibold">{@label}</span>
      <input
        type={@type}
        name={@name}
        value={@value}
        autocomplete={@autocomplete}
        autocapitalize="none"
        class={["input w-full", @errors && "input-error"]}
      />
      <span :if={@hint && !@errors} class="mt-1 block text-xs text-base-content/60">{@hint}</span>
      <span :for={msg <- @errors || []} class="mt-1 block text-xs text-error">{msg}</span>
    </label>
    """
  end
end
