defmodule RutaRadarWeb.TargetLive.Form do
  use RutaRadarWeb, :live_view

  alias RutaRadar.{Monitor, Settings, Targets}
  alias RutaRadar.Targets.Target

  @impl true
  def mount(params, _session, socket) do
    user = socket.assigns.current_user

    case socket.assigns.live_action do
      :new ->
        {:ok, assign_form(socket, %Target{}, "Añadir servicio")}

      :edit ->
        case Targets.get(user, params["id"]) do
          nil ->
            {:ok,
             socket |> put_flash(:error, "No existe ese servicio.") |> push_navigate(to: ~p"/")}

          target ->
            {:ok, assign_form(socket, target, "Editar #{target.name}")}
        end
    end
  end

  defp assign_form(socket, target, title) do
    socket
    |> assign(page_title: title, target: target, fixed: Settings.fixed_routes())
    |> assign(form: to_form(Targets.change(target)))
  end

  @impl true
  def handle_event("validate", %{"target" => params}, socket) do
    params = maybe_name(params)
    changeset = socket.assigns.target |> Targets.change(params) |> Map.put(:action, :validate)
    {:noreply, assign(socket, form: to_form(changeset))}
  end

  def handle_event("save", %{"target" => params}, socket) do
    params = maybe_name(params)

    result =
      case socket.assigns.live_action do
        :new -> Targets.create(socket.assigns.current_user, params)
        :edit -> Targets.update(socket.assigns.target, params)
      end

    case result do
      {:ok, target} ->
        if target.enabled, do: Monitor.check_now(target)

        {:noreply,
         socket
         |> put_flash(:info, "Guardado. Comprobando #{target.name}…")
         |> push_navigate(to: ~p"/objetivos/#{target.id}")}

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  defp maybe_name(%{"name" => name, "host" => host} = params) when name in [nil, ""] do
    case Target.normalize_host(host) do
      "" -> params
      host -> Map.put(params, "name", host |> String.split(".") |> hd() |> String.capitalize())
    end
  end

  defp maybe_name(params), do: params

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} active="estado" current_user={@current_user} signals={@signals}>
      <div class="max-w-2xl">
        <.link
          navigate={if @target.id, do: ~p"/objetivos/#{@target.id}", else: ~p"/"}
          class="text-sm text-base-content/70 hover:underline"
        >
          ← Volver
        </.link>
        <h1 class="mt-2 text-3xl font-extrabold">{@page_title}</h1>
        <p class="mt-1 text-base-content/70">
          Indica la dirección tal como la escribirías en el navegador. Se comprobará cada pocos minutos desde esta red.
        </p>

        <.form
          for={@form}
          id="target-form"
          phx-change="validate"
          phx-submit="save"
          class="panel mt-6 space-y-1 p-5"
        >
          <.input
            field={@form[:host]}
            label="Dirección"
            placeholder="servicio.ejemplo.com"
            autocomplete="off"
            phx-debounce="300"
          />
          <.input
            field={@form[:name]}
            label="Nombre"
            placeholder="Se rellena con la dirección"
            phx-debounce="300"
          />

          <div class="grid gap-3 sm:grid-cols-3">
            <.input
              field={@form[:mode]}
              type="select"
              label="Tipo"
              options={[{"Web (HTTPS)", "https"}, {"Solo puerto (TCP)", "tcp"}]}
            />
            <.input field={@form[:port]} type="number" label="Puerto" min="1" max="65535" />
            <.input
              :if={@form[:mode].value != "tcp"}
              field={@form[:path]}
              label="Ruta"
              placeholder="/"
            />
          </div>

          <div class="space-y-2 pt-2">
            <.input
              :if={@form[:mode].value != "tcp"}
              field={@form[:fixed_routes]}
              type="checkbox"
              label="Probar también por las rutas de control"
            />
            <p :if={@form[:mode].value != "tcp"} class="-mt-1 pl-8 text-xs text-base-content/60">
              Direcciones fijas de Cloudflare ({Enum.map_join(@fixed, ", ", & &1.ip)}). Si tu servicio no está detrás de Cloudflare, desactívalo.
            </p>
            <.input
              field={@form[:notify]}
              type="checkbox"
              label="Avisarme cuando falle o se recupere"
            />
            <.input field={@form[:enabled]} type="checkbox" label="Comprobar automáticamente" />
            <.input
              field={@form[:public]}
              type="checkbox"
              label="Mostrar en mi página de estado pública"
            />
          </div>

          <div class="flex gap-2 pt-4">
            <button type="submit" class="btn btn-primary" phx-disable-with="Guardando…">
              {if @target.id, do: "Guardar cambios", else: "Añadir y comprobar"}
            </button>
          </div>
        </.form>
      </div>
    </Layouts.app>
    """
  end
end
