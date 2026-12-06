defmodule RutaRadarWeb.ReportLive do
  use RutaRadarWeb, :live_view

  import RutaRadarWeb.UI

  alias RutaRadar.{Format, Local, Reports, Targets}

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns.current_user
    if connected?(socket), do: Reports.subscribe(user)

    {:ok,
     assign(socket,
       page_title: "Informes",
       targets: Targets.list(user),
       reports: Reports.list(user),
       generating: false,
       error: nil
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    today = Local.now() |> NaiveDateTime.to_date()

    selected =
      if params["objetivo"],
        do: [params["objetivo"]],
        else: Enum.map(socket.assigns.targets, &to_string(&1.id))

    form =
      to_form(
        %{
          "target_ids" => selected,
          "from" => Date.to_iso8601(Date.add(today, -7)),
          "to" => Date.to_iso8601(today),
          "title" => ""
        },
        as: :report
      )

    {:noreply, assign(socket, form: form)}
  end

  @impl true
  def handle_event("validate", %{"report" => params}, socket),
    do: {:noreply, assign(socket, form: to_form(params, as: :report), error: nil)}

  def handle_event("generate", %{"report" => params}, socket) do
    user = socket.assigns.current_user

    params =
      params
      |> Map.update("target_ids", [], &Enum.reject(List.wrap(&1), fn id -> id == "" end))
      |> Map.update("title", nil, &if(String.trim(&1) == "", do: nil, else: String.trim(&1)))

    if params["target_ids"] == [] do
      {:noreply, assign(socket, error: "Elige al menos un servicio.")}
    else
      {:noreply,
       socket
       |> assign(generating: true, error: nil, form: to_form(params, as: :report))
       |> start_async(:generate, fn -> Reports.generate(user, params) end)}
    end
  end

  def handle_event("delete", %{"id" => id}, socket) do
    Reports.delete(socket.assigns.current_user, id)
    {:noreply, assign(socket, reports: Reports.list(socket.assigns.current_user))}
  end

  @impl true
  def handle_async(:generate, {:ok, {:ok, _report}}, socket) do
    {:noreply,
     socket
     |> assign(generating: false, reports: Reports.list(socket.assigns.current_user))
     |> put_flash(:info, "Informe generado y guardado.")}
  end

  def handle_async(:generate, {:ok, {:error, reason}}, socket),
    do: {:noreply, assign(socket, generating: false, error: to_string(reason))}

  def handle_async(:generate, {:exit, _}, socket),
    do: {:noreply, assign(socket, generating: false, error: "Falló al generar el informe.")}

  @impl true
  def handle_info({:report_ready, _report}, socket),
    do: {:noreply, assign(socket, reports: Reports.list(socket.assigns.current_user))}

  def handle_info(_message, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} active="informes" current_user={@current_user} signals={@signals}>
      <h1 class="text-3xl font-extrabold sm:text-4xl">Informes con pruebas</h1>
      <p class="mt-1 max-w-prose text-base-content/70">
        Un paquete ZIP con el informe legible, todas las comprobaciones en bruto encadenadas por huellas SHA-256 y un sello de tiempo de una autoridad externa. Sirve para reclamar al operador o aportarlo como prueba.
      </p>

      <div class="mt-8 grid gap-8 lg:grid-cols-[minmax(0,2fr)_minmax(0,3fr)]">
        <section>
          <h2 class="text-xl font-bold">Nuevo informe</h2>
          <.empty_state :if={@targets == []} icon="hero-map" title="Primero añade un servicio">
            Los informes recogen las comprobaciones de tus servicios.
          </.empty_state>
          <.form
            :if={@targets != []}
            for={@form}
            id="report-form"
            phx-change="validate"
            phx-submit="generate"
            class="panel mt-3 p-5"
          >
            <.checkbox_group
              field={@form[:target_ids]}
              label="Servicios"
              columns="grid-cols-1"
              options={Enum.map(@targets, &%{value: to_string(&1.id), label: &1.name, hint: &1.host})}
            />
            <div class="grid grid-cols-2 gap-3">
              <.input field={@form[:from]} type="date" label="Desde" />
              <.input field={@form[:to]} type="date" label="Hasta" />
            </div>
            <.input
              field={@form[:title]}
              label="Título (opcional)"
              placeholder="Informe de accesibilidad del … al …"
            />
            <p :if={@error} class="mb-3 text-sm text-error">{@error}</p>
            <button type="submit" class="btn btn-primary w-full" disabled={@generating}>
              {if @generating, do: "Generando y sellando…", else: "Generar informe"}
            </button>
          </.form>
        </section>

        <section>
          <h2 class="text-xl font-bold">Generados</h2>
          <p :if={@reports == []} class="mt-3 text-base-content/65">Todavía no hay informes.</p>
          <ul class="mt-3 space-y-3">
            <li :for={report <- @reports} id={"report-#{report.id}"} class="panel p-4">
              <div class="flex flex-wrap items-start justify-between gap-2">
                <div class="min-w-0">
                  <p class="font-bold">{report.title}</p>
                  <p class="text-sm text-base-content/65">
                    {Format.datetime(report.inserted_at)} · {Format.bytes(report.size)} · {report.checks_count} comprobaciones · {report.incidents_count} incidentes
                  </p>
                </div>
                <div class="flex gap-1">
                  <a
                    href={~p"/informes/#{report.id}/ver"}
                    target="_blank"
                    rel="noopener"
                    class="btn btn-ghost btn-xs"
                  >Ver</a>
                  <a href={~p"/informes/#{report.id}/descargar"} class="btn btn-primary btn-xs">Descargar ZIP</a>
                  <button
                    type="button"
                    phx-click="delete"
                    phx-value-id={report.id}
                    class="btn btn-ghost btn-xs text-error"
                    aria-label="Borrar informe"
                  >
                    <.icon name="hero-trash" class="size-4" />
                  </button>
                </div>
              </div>
              <p class="mt-2 text-xs">
                <span class={["chip", if(report.tsa_time, do: "tone-ok", else: "tone-warn")]}>
                  {report.tsa_status}{if report.tsa_time, do: " · #{report.tsa_time}", else: ""}
                </span>
              </p>
              <p class="hash mt-2 text-base-content/60" title="SHA-256 del ZIP">
                SHA-256 {report.sha256}
              </p>
            </li>
          </ul>
        </section>
      </div>
    </Layouts.app>
    """
  end
end
