defmodule RutaRadarWeb.TargetLive.Show do
  use RutaRadarWeb, :live_view

  import RutaRadarWeb.UI

  alias RutaRadar.{Format, Monitor, Targets}
  alias RutaRadar.Probe.Classifier
  alias RutaRadar.Targets.{Check, Incident, Target}

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    case Targets.get(socket.assigns.current_user, id) do
      nil ->
        {:ok, socket |> put_flash(:error, "No existe ese servicio.") |> push_navigate(to: ~p"/")}

      target ->
        if connected?(socket), do: Targets.subscribe(socket.assigns.current_user)
        {:ok, socket |> assign(busy: false) |> load(target)}
    end
  end

  defp load(socket, %Target{} = target) do
    check = Targets.latest_check(target)
    data = if check, do: Check.decoded(check), else: %{}

    assign(socket,
      page_title: target.name,
      target: target,
      check: check,
      data: data,
      day: Targets.bucketed_timeline(target, 24, 96),
      week: Targets.bucketed_timeline(target, 24 * 7, 84),
      uptime: Targets.uptime(target, 30),
      heat: Targets.heatmap([target.id], 90),
      incidents:
        Targets.list_incidents(socket.assigns.current_user, target_id: target.id, limit: 12)
    )
  end

  @impl true
  def handle_event("check", _params, socket) do
    Monitor.check_now(socket.assigns.target)
    {:noreply, assign(socket, busy: true)}
  end

  def handle_event("delete", _params, socket) do
    {:ok, _} = Targets.delete(socket.assigns.target)

    {:noreply,
     socket
     |> put_flash(:info, "Servicio borrado junto con su historial.")
     |> push_navigate(to: ~p"/")}
  end

  def handle_event("toggle", _params, socket) do
    {:ok, target} =
      Targets.update(socket.assigns.target, %{enabled: !socket.assigns.target.enabled})

    {:noreply, load(socket, target)}
  end

  @impl true
  def handle_info(
        {:target_checked, %{id: id} = target, _check, _incident},
        %{assigns: %{target: %{id: id}}} = socket
      ),
      do: {:noreply, socket |> assign(busy: false) |> load(target)}

  def handle_info({:checking, id}, %{assigns: %{target: %{id: id}}} = socket),
    do: {:noreply, assign(socket, busy: true)}

  def handle_info({:checked, id}, %{assigns: %{target: %{id: id}}} = socket),
    do: {:noreply, assign(socket, busy: false)}

  def handle_info(_message, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} active="estado" current_user={@current_user} signals={@signals}>
      <.link navigate={~p"/"} class="text-sm text-base-content/70 hover:underline">← Estado</.link>
      <div class={["mt-2 flex flex-wrap items-end justify-between gap-4", @busy && "checking"]}>
        <div class="min-w-0">
          <h1 class="flex items-center gap-3 text-3xl font-extrabold sm:text-4xl">
            <.lamp status={@target.last_status} class="size-4" /> {@target.name}
          </h1>

          <p class="mt-1 break-all text-base-content/65">{Target.url(@target)}</p>
        </div>

        <div class="sm:text-right">
          <.status_word status={@target.enabled && @target.last_status} class="text-3xl" />
          <p class="text-sm text-base-content/60">
            {if @target.enabled,
              do: "desde #{Format.datetime(@target.status_since)}",
              else: "Comprobación en pausa"}
          </p>
        </div>
      </div>

      <p :if={@target.last_reason} class="mt-4 max-w-prose text-base-content/85">
        {@target.last_reason}
      </p>

      <div class="mt-5 flex flex-wrap gap-2">
        <button type="button" phx-click="check" class="btn btn-primary btn-sm" disabled={@busy}>
          <.icon name="hero-arrow-path" class={["size-4", @busy && "motion-safe:animate-spin"]} /> {if @busy,
            do: "Comprobando…",
            else: "Comprobar ahora"}
        </button>

        <.link navigate={~p"/informes?objetivo=#{@target.id}"} class="btn btn-ghost btn-sm">
          <.icon name="hero-document-check" class="size-4" /> Informe con pruebas
        </.link>

        <a href={~p"/objetivos/#{@target.id}/comprobaciones.csv?dias=30"} class="btn btn-ghost btn-sm">
          <.icon name="hero-table-cells" class="size-4" /> CSV de 30 días
        </a>

        <.link navigate={~p"/objetivos/#{@target.id}/editar"} class="btn btn-ghost btn-sm">
          <.icon name="hero-pencil-square" class="size-4" /> Editar
        </.link>

        <button type="button" phx-click="toggle" class="btn btn-ghost btn-sm">
          {if @target.enabled, do: "Pausar", else: "Reanudar"}
        </button>

        <button
          type="button"
          phx-click={open_dialog("delete-dialog")}
          class="btn btn-ghost btn-sm text-error"
        >
          Borrar
        </button>
      </div>

      <section :if={@data["routes"]} class="panel mt-8 p-5">
        <h2 class="text-xl font-bold">Rutas en la última comprobación</h2>

        <p class="mt-1 text-sm text-base-content/65">
          {Format.datetime_seconds(@check.at)}. Las líneas gruesas salen del DNS; las finas son rutas de control.
          <span :if={get_in(@data, ["hayahora", "listed"]) not in [nil, []]}>⚑ = listada por hayahora.futbol.</span>
        </p>

        <div class="mt-4">
          <.route_map id="route-map" routes={@data["routes"]} service={@target.host} />
        </div>

        <div class="mt-4 overflow-x-auto">
          <table class="table table-sm">
            <thead>
              <tr>
                <th>IP</th>

                <th>Origen</th>

                <th class="text-right">TCP</th>

                <th>TLS</th>

                <th>HTTP</th>

                <th>Nodo</th>

                <th>Resultado</th>
              </tr>
            </thead>

            <tbody>
              <tr :for={route <- @data["routes"]}>
                <td class="whitespace-nowrap font-semibold">
                  {route["ip"]}<span :if={route["hayahora"]} title="Listada por hayahora.futbol"> ⚑</span>
                </td>

                <td>{if route["source"] == "dns", do: "DNS", else: route["label"]}</td>

                <td class="text-right">{ms(route["tcp"], route["tcp_ms"])}</td>

                <td>
                  {if route["tls"],
                    do: (route["tls"] == "ok" && "ok #{route["tls_ms"]} ms") || explain(route["tls"]),
                    else: "—"}
                </td>

                <td>
                  {route["status"] || (route["http"] && explain(route["http"])) || "—"}{route[
                    "error_code"
                  ] && " (#{route["error_code"]})"}
                </td>

                <td class="whitespace-nowrap" title={route["cf_ray"]}>{route["colo"] || "—"}</td>

                <td>
                  <span class={"chip tone-#{verdict_tone(route["verdict"])}"}>
                    <.lamp
                      status={
                        case route["verdict"] do
                          "ok" -> "ok"
                          "origin" -> "origin_down"
                          _ -> "blocked"
                        end
                      }
                      class="size-2"
                    /> {case route["verdict"] do
                      "ok" -> "Llega"
                      "origin" -> "Error del servicio"
                      _ -> "No llega"
                    end}
                  </span>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </section>

      <div class="mt-6 grid gap-6 lg:grid-cols-2">
        <section :if={@data["dns"]} class="panel p-5">
          <h2 class="text-xl font-bold">Resolución DNS</h2>

          <p class="mt-1 text-sm text-base-content/65">{dns_state(@data["dns"]["state"])}</p>

          <dl class="kv mt-4 text-sm">
            <dt>DNS de tu red</dt>

            <dd>{dns_value(@data["dns"]["system"])}</dd>

            <%= for {name, value} <- @data["dns"]["doh"] || %{} do %>
              <dt>DoH {String.capitalize(name)}</dt>

              <dd>{dns_value(value)}</dd>
            <% end %>
          </dl>
        </section>

        <section class="panel p-5">
          <h2 class="text-xl font-bold">Datos</h2>

          <dl class="kv mt-4 text-sm">
            <dt>Accesible (30 días)</dt>

            <dd>{if @uptime, do: "#{@uptime} %", else: "sin datos"}</dd>

            <dt :if={@target.cert_expires_at}>Certificado</dt>

            <dd :if={@target.cert_expires_at}>
              caduca el {Format.datetime(@target.cert_expires_at)} ({DateTime.diff(
                @target.cert_expires_at,
                DateTime.utc_now(),
                :day
              )} días)
            </dd>

            <dt :if={get_in(@data, ["connection", "trace", "ip"])}>Tu IP pública</dt>

            <dd :if={get_in(@data, ["connection", "trace", "ip"])}>
              {get_in(@data, ["connection", "trace", "ip"])} · sale por {get_in(@data, [
                "connection",
                "trace",
                "colo"
              ])}
            </dd>

            <dt :if={@check}>Último eslabón</dt>

            <dd :if={@check} class="hash">{@check.hash}</dd>
          </dl>
        </section>
      </div>

      <section class="panel mt-6 p-5">
        <h2 class="text-xl font-bold">Historial</h2>

        <h3 class="mt-4 text-sm font-semibold">Últimas 24 horas</h3>

        <div class="mt-2"><.strip buckets={@day} label="Últimas 24 horas" /></div>

        <h3 class="mt-5 text-sm font-semibold">Últimos 7 días</h3>

        <div class="mt-2"><.strip buckets={@week} label="Últimos 7 días" /></div>

        <div class="mt-3 flex flex-wrap gap-4 text-xs text-base-content/65">
          <span class="inline-flex items-center gap-1.5"><.lamp status="ok" class="size-2" />
          Accesible</span>
          <span class="inline-flex items-center gap-1.5"><.lamp status="partial" class="size-2" />
          Parcial o error del servicio</span>
          <span class="inline-flex items-center gap-1.5"><.lamp status="blocked" class="size-2" />
          Bloqueado o inaccesible</span>
        </div>

        <h3 class="mt-6 text-sm font-semibold">¿Cuándo falla? Horas con incidentes en 90 días</h3>

        <div class="mt-2 max-w-xl"><.heatmap data={@heat} /></div>
      </section>

      <section class="mt-6">
        <h2 class="text-xl font-bold">Incidentes</h2>

        <p :if={@incidents == []} class="mt-2 text-base-content/65">Ninguno registrado.</p>

        <ul class="mt-3 divide-y divide-base-content/10">
          <li :for={incident <- @incidents} class="py-3">
            <.link
              navigate={~p"/incidentes/#{incident.id}"}
              class="flex flex-wrap items-center justify-between gap-2 hover:underline"
            >
              <span class="flex items-center gap-2 font-semibold">
                <.lamp status={incident.kind} /> {Classifier.label(incident.kind)}
                <span :if={not Incident.confirmed?(incident)} class="chip">puntual</span>
              </span>

              <span class="text-sm text-base-content/65">
                {Format.datetime(incident.started_at)} · {Format.duration(
                  Incident.duration_seconds(incident)
                )}{if Incident.ongoing?(incident), do: " · sigue", else: ""}
              </span>
            </.link>
          </li>
        </ul>
      </section>

      <.confirm_dialog
        id="delete-dialog"
        title="¿Borrar este servicio?"
        confirm="Borrar"
        on_confirm={JS.push("delete")}
      >
        Se borran también sus comprobaciones e incidentes. Los informes ya generados se conservan.
      </.confirm_dialog>
    </Layouts.app>
    """
  end

  defp ms("ok", value) when is_integer(value), do: "#{value} ms"
  defp ms(nil, _), do: "—"
  defp ms(state, _), do: explain(state)

  defp dns_state("ok"), do: "Tu DNS y los DNS cifrados coinciden."

  defp dns_state("divergent"),
    do:
      "Tu DNS da direcciones distintas a los DNS cifrados. Puede ser normal en servicios con muchas IP."

  defp dns_state("tampered"),
    do: "Tu DNS devuelve una dirección privada o falsa: posible bloqueo por DNS."

  defp dns_state("blocked"),
    do: "Tu DNS no resuelve el nombre y los DNS cifrados sí: bloqueo por DNS."

  defp dns_state("failed"), do: "Nadie resuelve el nombre."
  defp dns_state(_), do: ""

  defp dns_value(%{"ips" => []}), do: "sin direcciones"
  defp dns_value(%{"ips" => ips}), do: Enum.join(ips, ", ")
  defp dns_value(%{"error" => error}), do: "error: #{explain(error)}"
  defp dns_value(_), do: "—"
end
