defmodule RutaRadar.Reports.Html do
  use Phoenix.Component

  alias RutaRadar.Format
  alias RutaRadar.Probe.Classifier
  alias RutaRadar.Targets.Incident

  def render(context) do
    context
    |> document()
    |> Phoenix.HTML.Safe.to_iodata()
    |> IO.iodata_to_binary()
  end

  defp document(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="es">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <title>{@title}</title>
        <style>
          :root { --ink:#14213d; --muted:#5b6478; --line:#d5dbe5; --bad:#b42318; --warn:#b54708; --ok:#067647; --sign:#16305c; }
          * { box-sizing: border-box; }
          body { margin: 0; font: 15px/1.55 "Segoe UI", system-ui, -apple-system, Roboto, sans-serif; color: var(--ink); background: #f4f6fa; }
          main { max-width: 980px; margin: 0 auto; padding: 32px 28px 64px; background: #fff; }
          header { border-bottom: 4px solid var(--sign); padding-bottom: 18px; margin-bottom: 28px; }
          h1 { font-size: 26px; line-height: 1.2; margin: 0 0 6px; }
          h2 { font-size: 19px; margin: 36px 0 10px; padding-top: 10px; border-top: 1px solid var(--line); }
          h3 { font-size: 16px; margin: 22px 0 6px; }
          p { margin: 0 0 10px; max-width: 75ch; }
          .meta { color: var(--muted); font-size: 13.5px; }
          dl { display: grid; grid-template-columns: max-content 1fr; gap: 4px 18px; margin: 0; }
          dt { color: var(--muted); }
          dd { margin: 0; }
          table { width: 100%; border-collapse: collapse; margin: 8px 0 16px; font-size: 13.5px; }
          th, td { text-align: left; padding: 6px 8px; border-bottom: 1px solid var(--line); vertical-align: top; }
          th { font-weight: 600; color: var(--muted); }
          td.num, th.num { text-align: right; font-variant-numeric: tabular-nums; }
          code, pre { font-family: ui-monospace, "Cascadia Mono", Consolas, monospace; font-size: 12px; }
          code { word-break: break-all; }
          pre { background: #f3f5f9; border: 1px solid var(--line); padding: 10px; overflow-x: auto; white-space: pre-wrap; }
          .s { display: inline-block; padding: 1px 8px; border-radius: 4px; font-size: 12.5px; font-weight: 600; background: #eef1f6; }
          .s-ok { color: var(--ok); background: #e7f6ee; }
          .s-blocked, .s-down, .s-dns_blocked { color: var(--bad); background: #fdeceb; }
          .s-partial, .s-origin_down, .s-dns_error { color: var(--warn); background: #fef3e6; }
          .s-offline { color: var(--muted); }
          .incident { border: 1px solid var(--line); border-left: 4px solid var(--bad); padding: 12px 16px; margin: 12px 0; break-inside: avoid; }
          .incident.transient { border-left-color: var(--line); }
          .note { background: #f3f6fb; border: 1px solid var(--line); padding: 12px 16px; }
          @media print { body { background: #fff; } main { padding: 0; } h2 { break-after: avoid; } }
        </style>
      </head>
      <body>
        <main>
          <header>
            <h1>{@title}</h1>
            <p class="meta">
              Generado el {Format.datetime_seconds(@generated_at)} por RutaRadar {@version}.
              Periodo: {Format.datetime(@from)} a {Format.datetime(@to)} (hora local).
            </p>
          </header>

          <section>
            <h2>Resumen</h2>
            <dl>
              <dt>Titular</dt>
              <dd>{RutaRadar.Accounts.User.label(@user)}</dd>
              <dt>Operador indicado</dt>
              <dd>{@isp}</dd>
              <dt>IP pública observada</dt>
              <dd>{if @public_ips == [], do: "no disponible", else: Enum.join(@public_ips, ", ")}</dd>
              <dt>Incidentes confirmados</dt>
              <dd>{Enum.count(@incidents, &Incident.confirmed?/1)}</dd>
            </dl>

            <table>
              <thead>
                <tr>
                  <th>Servicio</th>
                  <th class="num">Comprobaciones</th>
                  <th class="num">Accesible</th>
                  <th class="num">Con fallo</th>
                  <th>Cadena</th>
                </tr>
              </thead>
              <tbody>
                <tr :for={section <- @sections}>
                  <td>
                    <strong>{section.target.name}</strong><br /><code>{section.target.host}</code>
                  </td>
                  <td class="num">{section.stats.total}</td>
                  <td class="num">{percent(section.stats.ok_percent)}</td>
                  <td class="num">{failures(section.stats.counts)}</td>
                  <td>{chain(section.verify)}</td>
                </tr>
                <tr>
                  <td>
                    <strong>Tu conexión</strong><br /><span class="meta">referencias 1.1.1.1, 8.8.8.8, 9.9.9.9</span>
                  </td>
                  <td class="num">{@connection.stats.total}</td>
                  <td class="num">{percent(@connection.stats.ok_percent)}</td>
                  <td class="num">{Map.get(@connection.stats.counts, "offline", 0)}</td>
                  <td>{chain(@connection.verify)}</td>
                </tr>
              </tbody>
            </table>
          </section>

          <section>
            <h2>Incidentes</h2>
            <p :if={@incidents == []}>No se registró ningún incidente en el periodo.</p>
            <div
              :for={incident <- @incidents}
              class={["incident", not Incident.confirmed?(incident) && "transient"]}
            >
              <% details = Incident.details(incident) %>
              <h3>
                <span class={"s s-#{incident.kind}"}>{Classifier.label(incident.kind)}</span>
                {target_name(@targets, incident)}
              </h3>
              <dl>
                <dt>Inicio</dt>
                <dd>{Format.datetime_seconds(incident.started_at)}</dd>
                <dt>Fin</dt>
                <dd>
                  {if incident.ended_at,
                    do: Format.datetime_seconds(incident.ended_at),
                    else: "en curso al generar el informe"}
                </dd>
                <dt>Duración</dt>
                <dd>
                  {Format.duration(Incident.duration_seconds(incident))} · {incident.checks_count} comprobaciones
                </dd>
                <dt :if={details["reason"]}>Diagnóstico</dt>
                <dd :if={details["reason"]}>{details["reason"]}</dd>
                <dt :if={(details["failing_ips"] || []) != []}>IP sin respuesta</dt>
                <dd :if={(details["failing_ips"] || []) != []}>
                  {Enum.join(details["failing_ips"], ", ")}
                </dd>
                <dt :if={(details["working_ips"] || []) != []}>IP que sí respondían</dt>
                <dd :if={(details["working_ips"] || []) != []}>
                  {Enum.join(details["working_ips"], ", ")}
                </dd>
                <dt :if={(details["hayahora_listed"] || []) != []}>hayahora.futbol</dt>
                <dd :if={(details["hayahora_listed"] || []) != []}>
                  Listadas como bloqueadas: {Enum.join(details["hayahora_listed"], ", ")}
                </dd>
                <dt :if={details["first_check"]}>Primera comprobación</dt>
                <dd :if={details["first_check"]}><code>{details["first_check"]}</code></dd>
              </dl>
              <p :if={not Incident.confirmed?(incident)} class="meta">
                Fallo puntual (una sola comprobación): no se considera incidente confirmado.
              </p>
              <div :if={details["trace"]}>
                <h3>Traza de red hasta {details["trace"]["ip"]}</h3>
                <pre>{details["trace"]["output"] || details["trace"]["error"]}</pre>
              </div>
            </div>
          </section>

          <section :for={section <- @sections}>
            <h2>Cronología · {section.target.name}</h2>
            <p class="meta">
              {section.target.host}:{section.target.port}{if section.target.mode == "https",
                do: section.target.path,
                else: " (TCP)"}
            </p>
            <table :if={section.stats.transitions != []}>
              <thead>
                <tr>
                  <th>Estado</th>
                  <th>Desde</th>
                  <th>Hasta</th>
                  <th class="num">Comprob.</th>
                  <th>Huella de la primera</th>
                </tr>
              </thead>
              <tbody>
                <tr :for={t <- section.stats.transitions}>
                  <td><span class={"s s-#{t.status}"}>{Classifier.label(t.status)}</span></td>
                  <td>{Format.datetime_seconds(t.from)}</td>
                  <td>{Format.datetime_seconds(t.to)}</td>
                  <td class="num">{t.count}</td>
                  <td><code>{String.slice(t.hash, 0, 16)}…</code></td>
                </tr>
              </tbody>
            </table>
            <p :if={section.stats.transitions == []}>Sin comprobaciones en el periodo.</p>
          </section>

          <section>
            <h2>Cómo se mide</h2>
            <p>
              En cada ronda se comprueba primero la conexión a Internet abriendo una conexión TCP con tres servidores de referencia (1.1.1.1, 8.8.8.8 y 9.9.9.9). Si ninguno responde, la ronda se registra como «sin conexión» y no se evalúan los servicios.
            </p>
            <p>
              Para cada servicio se resuelve el nombre con el DNS del sistema y con dos DNS cifrados (DoH de Cloudflare y Google). Después se prueba cada dirección IP por separado: conexión TCP, negociación TLS validando el certificado para ese nombre (SNI) y una petición HTTP. Así se distingue si falla la red hasta una IP concreta, el cifrado o el propio servicio.
            </p>
            <p>
              Las rutas de control son direcciones fijas de la misma red de distribución que sirven el mismo servicio por otro camino. Si el servicio responde por ellas pero no por las direcciones que da el DNS, el fallo está en el camino, no en el servicio.
            </p>
            <p :if={@fixed_routes != []} class="meta">
              Rutas de control: {Enum.map_join(@fixed_routes, ", ", &"#{&1.ip} (#{&1.label})")}.
            </p>
          </section>

          <section>
            <h2>Integridad</h2>
            <div class="note">
              <p>
                Cada comprobación incluye la huella SHA-256 de la anterior, de modo que forman una cadena: cambiar, borrar o insertar una sola comprobación la rompe. Las huellas de todos los ficheros del paquete están en <code>manifiesto.json</code>, y ese manifiesto se sella con una autoridad de sellado de tiempo (RFC 3161) cuando está disponible.
              </p>
              <p>
                Para comprobarlo, descomprime el paquete y ejecuta <code>python3 verificar.py</code>. Las instrucciones para validar el sello con OpenSSL están en <code>LEEME.txt</code>.
              </p>
            </div>
          </section>
        </main>
      </body>
    </html>
    """
  end

  defp percent(nil), do: "—"
  defp percent(value), do: "#{:erlang.float_to_binary(value, decimals: 2)} %"

  defp failures(counts), do: counts |> Map.drop(["ok", "offline"]) |> Map.values() |> Enum.sum()

  defp chain({:ok, _head, 0}), do: "sin datos"
  defp chain({:ok, _head, count}), do: "íntegra (#{count})"
  defp chain({:error, {reason, id}}), do: "ROTA en ##{id} (#{reason})"

  defp target_name(_targets, %Incident{target_id: nil}), do: "Tu conexión a Internet"

  defp target_name(targets, %Incident{target_id: id}),
    do: (targets[id] && targets[id].name) || "Servicio ##{id}"
end
