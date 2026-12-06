defmodule RutaRadarWeb.DashboardLive do
  use RutaRadarWeb, :live_view

  import RutaRadarWeb.UI

  alias RutaRadar.{Format, Monitor, Targets}
  alias RutaRadar.Probe.Classifier
  alias RutaRadar.Targets.{Check, Target}

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns.current_user
    if connected?(socket), do: Targets.subscribe(user)

    {:ok,
     socket
     |> assign(page_title: "Estado", busy: MapSet.new())
     |> load()}
  end

  defp load(socket) do
    boards = socket.assigns.current_user |> Targets.list() |> Enum.map(&board/1)
    assign(socket, boards: boards)
  end

  defp board(%Target{} = target) do
    check = Targets.latest_check(target)
    data = if check, do: Check.decoded(check), else: %{}

    %{
      target: target,
      routes: data["routes"] || [],
      buckets: Targets.bucketed_timeline(target, 24, 96)
    }
  end

  @impl true
  def handle_event("check", %{"id" => id}, socket) do
    if target = Targets.get(socket.assigns.current_user, id), do: Monitor.check_now(target)
    {:noreply, socket}
  end

  def handle_event("check_all", _params, socket) do
    socket.assigns.boards
    |> Enum.filter(& &1.target.enabled)
    |> Enum.each(&Monitor.check_now(&1.target))

    {:noreply, socket}
  end

  @impl true
  def handle_info({:checking, id}, socket),
    do: {:noreply, update(socket, :busy, &MapSet.put(&1, id))}

  def handle_info({:checked, id}, socket),
    do: {:noreply, update(socket, :busy, &MapSet.delete(&1, id))}

  def handle_info({:target_checked, target, check, incident}, socket) do
    socket =
      socket
      |> update(:busy, &MapSet.delete(&1, target.id))
      |> update(:boards, fn boards ->
        Enum.map(boards, fn
          %{target: %{id: id}} = b when id == target.id ->
            %{
              b
              | target: target,
                routes: Check.decoded(check)["routes"] || [],
                buckets: Targets.bucketed_timeline(target, 24, 96)
            }

          b ->
            b
        end)
      end)

    {:noreply, maybe_notify(socket, target, incident)}
  end

  def handle_info({event, _target}, socket) when event in [:target_saved, :target_deleted],
    do: {:noreply, load(socket)}

  def handle_info(_message, socket), do: {:noreply, socket}

  defp maybe_notify(socket, target, %{checks_count: 2, ended_at: nil} = incident) do
    push_event(socket, "notify", %{
      title: "#{Classifier.label(incident.kind)}: #{target.name}",
      body: target.last_reason,
      tag: "incident-#{incident.id}",
      url: "/incidentes/#{incident.id}"
    })
  end

  defp maybe_notify(socket, _target, _incident), do: socket

  @impl true
  def render(assigns) do
    bad = Enum.count(assigns.boards, &Classifier.bad?(&1.target.last_status))
    assigns = assign(assigns, bad: bad)

    ~H"""
    <Layouts.app flash={@flash} active="estado" current_user={@current_user} signals={@signals}>
      <div class="flex flex-wrap items-end justify-between gap-4">
        <div>
          <h1 class="text-3xl font-extrabold sm:text-4xl">
            <%= cond do %>
              <% @signals.connection == "offline" -> %>
                Tu conexión no responde
              <% @boards == [] -> %>
                Empieza por un servicio
              <% @bad == 0 -> %>
                Todo llega
              <% @bad == 1 -> %>
                Un servicio con problemas
              <% true -> %>
                {@bad} servicios con problemas
            <% end %>
          </h1>

          <p class="mt-1 text-base-content/70">
            {length(@boards)} {if length(@boards) == 1,
              do: "servicio vigilado",
              else: "servicios vigilados"} desde esta red.
          </p>
        </div>

        <div class="flex gap-2">
          <button :if={@boards != []} type="button" phx-click="check_all" class="btn btn-ghost btn-sm">
            <.icon name="hero-arrow-path" class="size-4" /> Comprobar todo
          </button>

          <.link navigate={~p"/objetivos/nuevo"} class="btn btn-primary btn-sm">
            <.icon name="hero-plus" class="size-4" /> Añadir servicio
          </.link>
        </div>
      </div>

      <div
        :if={@signals.connection == "offline"}
        class="mt-6 rounded-box border border-warning/40 bg-warning/10 p-4 text-sm"
      >
        Ninguno de los servidores de referencia responde. Mientras dure, no se evalúan los servicios y el corte queda registrado como incidente de tu conexión.
      </div>

      <.empty_state :if={@boards == []} icon="hero-map" title="Aún no vigilas nada">
        Añade la dirección de un servicio tuyo (por ejemplo, el que publicas con un túnel de Cloudflare). RutaRadar lo probará por cada dirección IP que da el DNS y por rutas de control, y te avisará si tu operador corta el camino.
      </.empty_state>

      <div class="mt-8 space-y-5">
        <section
          :for={board <- @boards}
          id={"board-#{board.target.id}"}
          class={["panel reveal p-5", MapSet.member?(@busy, board.target.id) && "checking"]}
        >
          <div class="flex flex-wrap items-start justify-between gap-3">
            <div class="min-w-0">
              <.link
                navigate={~p"/objetivos/#{board.target.id}"}
                class="flex items-center gap-2 text-xl font-bold hover:underline"
              >
                <.lamp status={board.target.last_status} /> {board.target.name}
              </.link>

              <p class="mt-0.5 truncate text-sm text-base-content/60">{Target.url(board.target)}</p>
            </div>

            <div class="sm:text-right">
              <.status_word
                status={if board.target.enabled, do: board.target.last_status, else: nil}
                class="text-xl"
              />
              <p class="text-xs text-base-content/60">
                <%= cond do %>
                  <% not board.target.enabled -> %>
                    En pausa
                  <% board.target.status_since -> %>
                    desde {Format.datetime(board.target.status_since)}
                  <% true -> %>
                    sin comprobar
                <% end %>
              </p>
            </div>
          </div>

          <p :if={board.target.last_reason} class="mt-3 max-w-prose text-sm text-base-content/80">
            {board.target.last_reason}
          </p>

          <div :if={board.routes != []} class="mt-4">
            <.route_map
              id={"map-#{board.target.id}"}
              routes={board.routes}
              service={board.target.host}
            />
          </div>

          <div class="mt-4">
            <.strip buckets={board.buckets} label="Últimas 24 horas" />
            <div class="mt-1 flex justify-between text-xs text-base-content/55">
              <span>hace 24 h</span>
              <span>comprobado {Format.relative(board.target.last_checked_at)}</span>
            </div>
          </div>

          <div class="mt-4 flex flex-wrap gap-2">
            <button
              type="button"
              phx-click="check"
              phx-value-id={board.target.id}
              class="btn btn-sm btn-ghost"
              disabled={MapSet.member?(@busy, board.target.id)}
            >
              <.icon
                name="hero-arrow-path"
                class={[
                  "size-4",
                  MapSet.member?(@busy, board.target.id) && "motion-safe:animate-spin"
                ]}
              /> {if MapSet.member?(@busy, board.target.id),
                do: "Comprobando…",
                else: "Comprobar ahora"}
            </button>

            <.link navigate={~p"/objetivos/#{board.target.id}"} class="btn btn-sm btn-ghost">
              Ver rutas y pruebas
            </.link>
          </div>
        </section>
      </div>
    </Layouts.app>
    """
  end
end
