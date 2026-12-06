defmodule RutaRadarWeb.IncidentLive.Index do
  use RutaRadarWeb, :live_view

  import RutaRadarWeb.UI

  alias RutaRadar.{Format, Targets}
  alias RutaRadar.Probe.Classifier
  alias RutaRadar.Targets.Incident

  @filters [{"confirmados", "Confirmados"}, {"todos", "Todos"}, {"en-curso", "En curso"}]

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Targets.subscribe(socket.assigns.current_user)
    {:ok, assign(socket, page_title: "Incidentes", filters: @filters)}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    filter =
      if params["ver"] in Enum.map(@filters, &elem(&1, 0)), do: params["ver"], else: "confirmados"

    {:noreply, socket |> assign(filter: filter) |> load()}
  end

  defp load(socket) do
    incidents =
      socket.assigns.current_user
      |> Targets.list_incidents(limit: 200, confirmed: socket.assigns.filter != "todos")
      |> then(fn list ->
        if socket.assigns.filter == "en-curso",
          do: Enum.filter(list, &Incident.ongoing?/1),
          else: list
      end)

    assign(socket, incidents: incidents)
  end

  @impl true
  def handle_info({:target_checked, _target, _check, incident}, socket) when not is_nil(incident),
    do: {:noreply, load(socket)}

  def handle_info(_message, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} active="incidentes" current_user={@current_user} signals={@signals}>
      <h1 class="text-3xl font-extrabold sm:text-4xl">Incidentes</h1>
      <p class="mt-1 max-w-prose text-base-content/70">
        Cada vez que un servicio o tu conexión deja de responder. Un fallo de una sola comprobación se guarda como puntual; a partir de dos seguidas es un incidente confirmado y se avisa.
      </p>

      <nav class="mt-5 flex gap-1" aria-label="Filtro">
        <.link
          :for={{id, label} <- @filters}
          patch={~p"/incidentes?ver=#{id}"}
          aria-current={@filter == id && "page"}
          class="tab-link text-base-content/75"
        >
          {label}
        </.link>
      </nav>

      <.empty_state :if={@incidents == []} icon="hero-check-badge" title="Nada que contar">
        No hay incidentes con este filtro.
      </.empty_state>

      <div :if={@incidents != []} class="mt-4 overflow-x-auto">
        <table class="table">
          <thead>
            <tr>
              <th>Qué</th>
              <th>Servicio</th>
              <th>Inicio</th>
              <th>Duración</th>
              <th class="text-right">Comprob.</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={incident <- @incidents} class="hover:bg-base-content/5">
              <td>
                <.link
                  navigate={~p"/incidentes/#{incident.id}"}
                  class="flex items-center gap-2 font-semibold hover:underline"
                >
                  <.lamp status={incident.kind} /> {Classifier.label(incident.kind)}
                </.link>
              </td>
              <td>{if incident.target, do: incident.target.name, else: "Tu conexión"}</td>
              <td class="whitespace-nowrap">{Format.datetime(incident.started_at)}</td>
              <td class="whitespace-nowrap">
                {Format.duration(Incident.duration_seconds(incident))}
                <span :if={Incident.ongoing?(incident)} class="chip tone-bad ml-1">sigue</span>
              </td>
              <td class="text-right">{incident.checks_count}</td>
            </tr>
          </tbody>
        </table>
      </div>
    </Layouts.app>
    """
  end
end
