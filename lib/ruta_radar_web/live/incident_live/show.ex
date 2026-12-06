defmodule RutaRadarWeb.IncidentLive.Show do
  use RutaRadarWeb, :live_view

  import RutaRadarWeb.UI

  alias RutaRadar.{Format, Reports, Targets}
  alias RutaRadar.Probe.Classifier
  alias RutaRadar.Targets.Incident

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    case Targets.get_incident(socket.assigns.current_user, id) do
      nil ->
        {:ok,
         socket
         |> put_flash(:error, "No existe ese incidente.")
         |> push_navigate(to: ~p"/incidentes")}

      incident ->
        {:ok,
         assign(socket,
           page_title: "Incidente",
           incident: incident,
           details: Incident.details(incident),
           generating: false
         )}
    end
  end

  @impl true
  def handle_event("report", _params, socket) do
    incident = socket.assigns.incident
    user = socket.assigns.current_user
    from = DateTime.add(incident.started_at, -3600)
    to = DateTime.add(incident.ended_at || DateTime.utc_now(), 3600)

    ids =
      if incident.target_id,
        do: [incident.target_id],
        else: user |> Targets.list() |> Enum.map(& &1.id)

    name = if incident.target, do: incident.target.name, else: "tu conexión"

    params = %{
      "target_ids" => ids,
      "from" => from,
      "to" => to,
      "title" => "Incidente en #{name} del #{Format.datetime(incident.started_at)}"
    }

    {:noreply,
     socket
     |> assign(generating: true)
     |> start_async(:report, fn -> Reports.generate(user, params) end)}
  end

  @impl true
  def handle_async(:report, {:ok, {:ok, _report}}, socket) do
    {:noreply,
     socket
     |> put_flash(:info, "Informe generado.")
     |> push_navigate(to: ~p"/informes")}
  end

  def handle_async(:report, result, socket) do
    message =
      case result do
        {:ok, {:error, reason}} when is_binary(reason) -> reason
        _ -> "No se pudo generar el informe."
      end

    {:noreply, socket |> assign(generating: false) |> put_flash(:error, message)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} active="incidentes" current_user={@current_user} signals={@signals}>
      <.link navigate={~p"/incidentes"} class="text-sm text-base-content/70 hover:underline">← Incidentes</.link>

      <div class="mt-2 flex flex-wrap items-end justify-between gap-4">
        <div>
          <h1 class="flex items-center gap-3 text-3xl font-extrabold sm:text-4xl">
            <.lamp status={@incident.kind} class="size-4" /> {Classifier.label(@incident.kind)}
          </h1>
          <p class="mt-1 text-base-content/70">
            <%= if @incident.target do %>
              <.link navigate={~p"/objetivos/#{@incident.target.id}"} class="link">{@incident.target.name}</.link>
              · {@incident.target.host}
            <% else %>
              Tu conexión a Internet
            <% end %>
          </p>
        </div>
        <button type="button" phx-click="report" class="btn btn-primary btn-sm" disabled={@generating}>
          <.icon
            name="hero-document-check"
            class={["size-4", @generating && "motion-safe:animate-pulse"]}
          />
          {if @generating, do: "Generando y sellando…", else: "Generar informe de este incidente"}
        </button>
      </div>

      <div class="mt-6 grid gap-6 lg:grid-cols-[2fr_3fr]">
        <section class="panel p-5">
          <dl class="kv text-sm">
            <dt>Inicio</dt>
            <dd>{Format.datetime_seconds(@incident.started_at)}</dd>
            <dt>Fin</dt>
            <dd>
              {if @incident.ended_at,
                do: Format.datetime_seconds(@incident.ended_at),
                else: "sigue en curso"}
            </dd>
            <dt>Duración</dt>
            <dd>{Format.duration(Incident.duration_seconds(@incident))}</dd>
            <dt>Comprobaciones</dt>
            <dd>
              {@incident.checks_count}
              <span :if={not Incident.confirmed?(@incident)} class="text-base-content/60">(fallo puntual, sin aviso)</span>
            </dd>
            <dt :if={(@details["kinds"] || []) != []}>Estados vistos</dt>
            <dd :if={(@details["kinds"] || []) != []}>
              {Enum.map_join(@details["kinds"], ", ", &Classifier.label/1)}
            </dd>
            <dt :if={(@details["failing_ips"] || []) != []}>Sin respuesta</dt>
            <dd :if={(@details["failing_ips"] || []) != []}>
              {Enum.join(@details["failing_ips"], ", ")}
            </dd>
            <dt :if={(@details["working_ips"] || []) != []}>Sí respondían</dt>
            <dd :if={(@details["working_ips"] || []) != []}>
              {Enum.join(@details["working_ips"], ", ")}
            </dd>
            <dt :if={(@details["hayahora_listed"] || []) != []}>hayahora.futbol</dt>
            <dd :if={(@details["hayahora_listed"] || []) != []}>
              Listadas como bloqueadas: {Enum.join(@details["hayahora_listed"], ", ")}
            </dd>
            <dt :if={@details["public_ip"]}>Tu IP pública</dt>
            <dd :if={@details["public_ip"]}>{@details["public_ip"]}</dd>
            <dt :if={@details["first_check"]}>Primera prueba</dt>
            <dd :if={@details["first_check"]} class="hash">{@details["first_check"]}</dd>
          </dl>
          <p :if={@details["reason"]} class="mt-4 text-sm">{@details["reason"]}</p>
        </section>

        <section class="panel p-5">
          <h2 class="text-xl font-bold">Traza de red</h2>
          <%= cond do %>
            <% @details["trace"] && @details["trace"]["output"] -> %>
              <p class="mt-1 text-sm text-base-content/65">
                Camino hasta {@details["trace"]["ip"]} al empezar el incidente.
                <span :if={RutaRadar.Probe.Trace.last_hop(@details["trace"])}>
                  Último salto que respondió: {RutaRadar.Probe.Trace.last_hop(@details["trace"])}.
                </span>
              </p>
              <pre class="mt-3 max-h-96 overflow-auto rounded-field bg-base-300/60 p-3 text-xs leading-relaxed">{@details["trace"]["output"]}</pre>
            <% @details["trace"] -> %>
              <p class="mt-2 text-sm text-base-content/70">
                No se pudo trazar: {@details["trace"]["error"]}.
              </p>
            <% true -> %>
              <p class="mt-2 text-sm text-base-content/70">
                {if @incident.target_id,
                  do: "Se traza al empezar un incidente; aparecerá aquí en unos segundos.",
                  else: "Sin traza para cortes de tu conexión."}
              </p>
          <% end %>
        </section>
      </div>
    </Layouts.app>
    """
  end
end
