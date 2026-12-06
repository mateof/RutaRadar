defmodule RutaRadarWeb.StatusPageHTML do
  use RutaRadarWeb, :html

  import RutaRadarWeb.UI

  alias RutaRadar.Accounts.User
  alias RutaRadar.Format

  def show(assigns) do
    ~H"""
    <main class="mx-auto max-w-3xl px-4 py-10">
      <span class="plate text-lg">RutaRadar</span>
      <h1 class="mt-5 text-3xl font-extrabold">Estado de los servicios de {User.label(@owner)}</h1>

      <p class="mt-1 text-base-content/70">Se actualiza solo cada dos minutos.</p>

      <p :if={@targets == []} class="mt-8 text-base-content/70">No hay servicios públicos.</p>

      <section :for={item <- @targets} class="panel mt-6 p-5">
        <div class="flex flex-wrap items-baseline justify-between gap-2">
          <h2 class="flex items-center gap-2 text-xl font-bold">
            <.lamp status={item.target.last_status} /> {item.target.name}
          </h2>
          <.status_word status={item.target.last_status} class="text-lg" />
        </div>

        <p class="mt-1 text-sm text-base-content/65">
          Comprobado {Format.relative(item.target.last_checked_at)}
          <span :if={item.uptime}>· {item.uptime} % accesible en 30 días</span>
        </p>

        <div class="mt-4">
          <.strip buckets={item.buckets} label="Últimas 24 horas" />
          <div class="mt-1 flex justify-between text-xs text-base-content/55">
            <span>hace 24 h</span><span>ahora</span>
          </div>
        </div>
      </section>
    </main>
    """
  end
end
