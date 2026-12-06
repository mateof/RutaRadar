defmodule RutaRadarWeb.Layouts do
  use RutaRadarWeb, :html

  alias RutaRadarWeb.Themes

  embed_templates "layouts/*"

  @nav [
    {"estado", "Estado", "/", "hero-signal"},
    {"incidentes", "Incidentes", "/incidentes", "hero-exclamation-triangle"},
    {"informes", "Informes", "/informes", "hero-document-check"},
    {"ajustes", "Ajustes", "/ajustes", "hero-cog-6-tooth"}
  ]

  attr :flash, :map, required: true
  attr :active, :string, default: nil
  attr :current_user, :any, default: nil
  attr :signals, :map, default: nil
  slot :inner_block, required: true

  def app(assigns) do
    assigns = assign(assigns, nav: @nav, themes: Themes.all(), effects: Themes.effects())

    ~H"""
    <div class="min-h-screen pb-24 md:pb-12">
      <header class="app-header sticky top-0 z-40 border-b border-base-content/10 bg-base-100/85 backdrop-blur">
        <div class="mx-auto flex max-w-6xl items-center gap-4 px-4 py-3 sm:px-6">
          <.link navigate={~p"/"} class="plate text-lg" aria-label="RutaRadar, inicio">
            <svg viewBox="0 0 24 24" class="size-4" aria-hidden="true">
              <path
                d="M3 12 C8 12 9 6 14 6 L21 6"
                fill="none"
                stroke="currentColor"
                stroke-width="2.6"
                stroke-linecap="round"
              />
              <path
                d="M3 12 C8 12 9 18 14 18 L15 18"
                fill="none"
                stroke="currentColor"
                stroke-width="2.6"
                stroke-linecap="round"
                stroke-dasharray="1 4"
              />
            </svg>
            RutaRadar
          </.link>

          <nav class="hidden items-center gap-1 md:flex" aria-label="Principal">
            <.link
              :for={{id, label, path, icon} <- @nav}
              navigate={path}
              aria-current={@active == id && "page"}
              class="tab-link inline-flex items-center gap-1.5 text-base-content/75 hover:text-base-content"
            >
              <.icon name={icon} class="size-4" /> {label}
            </.link>
          </nav>

          <div class="ml-auto flex items-center gap-1.5">
            <.signals :if={@signals} signals={@signals} />
            <.appearance_menu themes={@themes} effects={@effects} />
            <.link
              :if={@current_user}
              href={~p"/logout"}
              method="delete"
              id="logout-link"
              class="btn btn-ghost btn-sm btn-square"
              aria-label="Cerrar sesión"
              title={"Cerrar sesión de #{RutaRadar.Accounts.User.label(@current_user)}"}
            >
              <.icon name="hero-arrow-left-start-on-rectangle" class="size-5" />
            </.link>
          </div>
        </div>
      </header>

      <main class="mx-auto max-w-6xl px-4 py-8 sm:px-6">
        {render_slot(@inner_block)}
      </main>

      <nav
        class="fixed inset-x-3 bottom-3 z-40 grid grid-cols-4 gap-1 rounded-box border border-base-content/10 bg-base-100/95 p-1.5 shadow-xl md:hidden"
        aria-label="Principal"
      >
        <.link
          :for={{id, label, path, icon} <- @nav}
          navigate={path}
          aria-current={@active == id && "page"}
          class={[
            "flex flex-col items-center gap-0.5 rounded-field py-1.5 text-[11px]",
            if(@active == id, do: "bg-primary/15 font-bold", else: "text-base-content/65")
          ]}
        >
          <.icon name={icon} class="size-5" /> {label}
        </.link>
      </nav>
      <.flash_group flash={@flash} />
    </div>
    """
  end

  attr :signals, :map, required: true

  def signals(assigns) do
    ~H"""
    <div class={["hidden items-center gap-3 pr-2 text-xs sm:flex", @signals.running && "checking"]}>
      <span
        class="inline-flex items-center gap-1.5"
        title={"Conexión a Internet · última prueba #{RutaRadar.Format.relative(@signals.connection_at)}"}
      >
        <RutaRadarWeb.UI.lamp status={@signals.connection} />
        <span class="hidden lg:inline">{if @signals.connection == "offline",
          do: "Sin Internet",
          else: "Internet"}</span>
      </span>

      <span
        :if={@signals.hayahora.enabled}
        class="inline-flex items-center gap-1.5"
        title={"Bloqueos de IP activos según hayahora.futbol (#{@signals.hayahora.isp})"}
      >
        <RutaRadarWeb.UI.lamp status={
          if @signals.hayahora.count > 0,
            do: "blocked",
            else: if(@signals.hayahora.error, do: nil, else: "ok")
        } />
        <span class="hidden lg:inline">
          {cond do
            @signals.hayahora.error -> "hayahora: sin datos"
            @signals.hayahora.count > 0 -> "#{@signals.hayahora.count} IP bloqueadas"
            true -> "Sin bloqueos"
          end}
        </span>
      </span>

      <span :if={@signals.next_round} class="hidden text-base-content/60 xl:inline">
        {if @signals.running, do: "Comprobando…", else: "Próxima ronda en"}
        <span
          :if={!@signals.running}
          id="next-round"
          phx-hook="Countdown"
          data-at={DateTime.to_iso8601(@signals.next_round)}
        ></span>
      </span>
    </div>
    """
  end

  attr :themes, :list, required: true
  attr :effects, :list, required: true

  def appearance_menu(assigns) do
    ~H"""
    <div class="dropdown dropdown-end">
      <div tabindex="0" role="button" class="btn btn-ghost btn-sm btn-square" aria-label="Apariencia">
        <.icon name="hero-swatch" class="size-5" />
      </div>

      <div
        tabindex="0"
        id="appearance-menu"
        phx-hook="ThemeOptions"
        class="dropdown-content z-50 mt-3 w-72 rounded-box border border-base-content/10 bg-base-100 p-3 shadow-2xl"
      >
        <p class="px-1 pb-2 text-sm font-bold">Tema</p>

        <div class="grid grid-cols-2 gap-1.5">
          <button
            :for={theme <- @themes}
            type="button"
            data-theme-option={theme.id}
            phx-click={JS.dispatch("phx:set-theme")}
            class="flex items-center gap-2 rounded-field px-2 py-1.5 text-left text-sm hover:bg-base-content/5 aria-pressed:bg-primary/15 aria-pressed:font-bold"
          >
            <span
              data-theme={theme.preview}
              class="flex shrink-0 overflow-hidden rounded-full border border-base-content/20"
            >
              <span class="size-3 bg-primary"></span> <span class="size-3 bg-secondary"></span>
              <span class="size-3 bg-accent"></span>
            </span>
            {theme.name}
          </button>
        </div>

        <p class="px-1 pb-2 pt-3 text-sm font-bold">Movimiento</p>

        <div class="join w-full">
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
      </div>
    </div>
    """
  end

  attr :flash, :map, required: true
  attr :id, :string, default: "flash-group"

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} /> <.flash kind={:error} flash={@flash} />
      <.flash
        id="client-error"
        kind={:error}
        title="Sin conexión"
        phx-disconnected={show(".phx-client-error #client-error") |> JS.remove_attribute("hidden")}
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        Reconectando <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title="Algo ha fallado"
        phx-disconnected={show(".phx-server-error #server-error") |> JS.remove_attribute("hidden")}
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        Reconectando <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end
end
