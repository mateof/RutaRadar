defmodule RutaRadarWeb.UI do
  use Phoenix.Component

  import RutaRadarWeb.CoreComponents, only: [icon: 1]

  alias Phoenix.LiveView.JS
  alias RutaRadar.Probe.Classifier

  def tone(status) when status in ["ok"], do: "ok"
  def tone(status) when status in ["partial", "origin_down", "dns_error"], do: "warn"
  def tone(status) when status in ["blocked", "down", "dns_blocked"], do: "bad"
  def tone(_), do: "off"

  def verdict_tone("ok"), do: "ok"
  def verdict_tone("origin"), do: "warn"
  def verdict_tone("blocked"), do: "bad"
  def verdict_tone(_), do: "off"

  attr :status, :string, default: nil
  attr :class, :string, default: nil

  def lamp(assigns) do
    ~H"""
    <span class={["lamp", "lamp-#{tone(@status)}", @class]} aria-hidden="true"></span>
    """
  end

  attr :status, :string, default: nil
  attr :class, :string, default: "text-2xl"

  def status_word(assigns) do
    ~H"""
    <span class={["status-word", "tone-#{tone(@status)}", @class]}>{Classifier.label(@status)}</span>
    """
  end

  attr :routes, :list, required: true
  attr :service, :string, required: true
  attr :id, :string, required: true

  def route_map(assigns) do
    routes = Enum.with_index(assigns.routes)
    count = max(length(assigns.routes), 1)
    height = max(count * 34 + 26, 96)
    cy = height / 2

    lines =
      Enum.map(routes, fn {route, index} ->
        y = 13 + 17 + index * 34 + (height - 26 - count * 34) / 2
        tone = verdict_tone(route["verdict"])
        control = route["source"] == "fixed"

        %{
          y: y,
          ip: route["ip"],
          tone: tone,
          control: control,
          left: "M 46 #{cy} C 120 #{cy}, 130 #{y}, 190 #{y} L 300 #{y}",
          right: "M 340 #{y} L 470 #{y} C 530 #{y}, 540 #{cy}, 594 #{cy}",
          note: route_note(route),
          hayahora: route["hayahora"] == true
        }
      end)

    assigns = assign(assigns, lines: lines, height: height, cy: cy)

    ~H"""
    <svg
      id={@id}
      class="route-map"
      viewBox={"0 0 640 #{@height}"}
      role="img"
      aria-label={"Rutas hasta #{@service}"}
    >
      <g :for={line <- @lines}>
        <path
          class={[
            "line",
            "line-#{if line.tone == "bad", do: "bad", else: line.tone}",
            line.control && "line-control"
          ]}
          d={line.left}
        />
        <path
          class={[
            "line",
            "line-#{case line.tone do
              "ok" -> "ok"
              "warn" -> "warn"
              _ -> "off"
            end}",
            line.control && "line-control"
          ]}
          d={line.right}
        />
        <g :if={line.tone == "bad"}>
          <line class="cut" x1="338" y1={line.y - 5} x2="348" y2={line.y + 5} />
          <line class="cut" x1="348" y1={line.y - 5} x2="338" y2={line.y + 5} />
        </g>

        <circle
          class={["stop", "stop-#{line.tone}"]}
          cx="320"
          cy={line.y}
          r={if line.control, do: 5, else: 7}
        />
        <text x="300" y={line.y - 9} text-anchor="end" class={line.control && "label-dim"}>
          {line.ip}{if line.hayahora, do: " ⚑", else: ""}
        </text>

        <text x="356" y={line.y - 9} class="label-dim label-note">{line.note}</text>
      </g>
      <circle class="node" cx="34" cy={@cy} r="12" />
      <circle class="node" cx="606" cy={@cy} r="12" />
      <text x="34" y={@cy + 30} text-anchor="middle" class="label-dim">Tu red</text>

      <text x="606" y={@cy + 30} text-anchor="middle" class="label-dim">Servicio</text>
    </svg>
    """
  end

  defp route_note(%{"verdict" => "ok", "colo" => colo} = route) when is_binary(colo),
    do: "#{route["status"]} · #{colo}"

  defp route_note(%{"verdict" => "ok"} = route), do: "#{route["status"] || "conecta"}"

  defp route_note(%{"verdict" => "origin"} = route),
    do: "error #{route["error_code"] || route["status"]}"

  defp route_note(%{"tcp" => "ok", "tls" => "alert:" <> _}), do: "TLS rechazado"

  defp route_note(%{"tcp" => "ok", "tls" => tls}) when is_binary(tls) and tls != "ok",
    do: "TLS #{explain(tls)}"

  defp route_note(%{"tcp" => tcp}) when is_binary(tcp) and tcp != "ok", do: explain(tcp)
  defp route_note(%{"http" => http}), do: "HTTP: #{explain(http)}"
  defp route_note(_), do: ""

  def explain("timeout"), do: "sin respuesta"
  def explain("refused"), do: "rechazada"
  def explain("reset"), do: "cortada"
  def explain("unreachable"), do: "inalcanzable"
  def explain(other), do: other

  attr :buckets, :list, required: true
  attr :label, :string, default: nil

  def strip(assigns) do
    ~H"""
    <div class="strip" role="img" aria-label={@label || "Historial"}>
      <span
        :for={bucket <- @buckets}
        class={bucket.status && "s-#{bucket.status}"}
        title={"#{RutaRadar.Format.datetime(bucket.at)} · #{if bucket.status, do: Classifier.label(bucket.status), else: "sin datos"}"}
      ></span>
    </div>
    """
  end

  attr :data, :map, required: true

  def heatmap(assigns) do
    max = assigns.data |> Map.values() |> Enum.max(fn -> 0 end)
    assigns = assign(assigns, max: max, days: ~w(L M X J V S D))

    ~H"""
    <div class="heat" role="img" aria-label="Horas con incidentes por día de la semana">
      <span></span>
      <span :for={hour <- 0..23} class="text-center text-base-content/50">
        {if rem(hour, 3) == 0, do: hour, else: ""}
      </span>

      <%= for {day, index} <- Enum.with_index(@days, 1) do %>
        <span class="self-center text-base-content/60">{day}</span>
        <span
          :for={hour <- 0..23}
          class="cell"
          style={heat_style(Map.get(@data, {index, hour}, 0), @max)}
          title={"#{day} #{hour}:00 · #{Map.get(@data, {index, hour}, 0)} incidentes"}
        ></span>
      <% end %>
    </div>
    """
  end

  defp heat_style(0, _max), do: nil

  defp heat_style(value, max) do
    "background: color-mix(in oklab, var(--color-error) #{round(25 + value / max(max, 1) * 75)}%, transparent)"
  end

  attr :icon, :string, required: true
  attr :title, :string, required: true
  slot :inner_block

  def empty_state(assigns) do
    ~H"""
    <div class="flex flex-col items-start gap-2 px-1 py-8">
      <.icon name={@icon} class="size-7 text-base-content/40" />
      <p class="text-lg font-bold">{@title}</p>

      <div class="max-w-prose text-base-content/70">{render_slot(@inner_block)}</div>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :confirm, :string, default: "Confirmar"
  attr :on_confirm, JS, required: true
  attr :danger, :boolean, default: true
  slot :inner_block

  def confirm_dialog(assigns) do
    ~H"""
    <dialog id={@id} class="modal" phx-mounted={JS.ignore_attributes(["open"])}>
      <div class="modal-box max-w-md p-6">
        <h3 class="text-lg font-bold">{@title}</h3>

        <div class="mt-2 text-sm text-base-content/75">{render_slot(@inner_block)}</div>

        <div class="modal-action">
          <button type="button" class="btn btn-ghost btn-sm" phx-click={close_dialog(@id)}>
            Cancelar
          </button>

          <button
            type="button"
            class={["btn btn-sm", if(@danger, do: "btn-error", else: "btn-primary")]}
            phx-click={@on_confirm |> close_dialog(@id)}
          >
            {@confirm}
          </button>
        </div>
      </div>

      <form method="dialog" class="modal-backdrop">
        <button type="submit" aria-label="Cerrar">cerrar</button>
      </form>
    </dialog>
    """
  end

  def open_dialog(js \\ %JS{}, id), do: JS.dispatch(js, "rutaradar:dialog-open", to: "#" <> id)

  def close_dialog(js \\ %JS{}, id),
    do: JS.dispatch(js, "rutaradar:dialog-close", to: "#" <> id)

  attr :field, Phoenix.HTML.FormField, required: true
  attr :options, :list, required: true
  attr :label, :string, default: nil
  attr :columns, :string, default: "sm:grid-cols-2"

  def checkbox_group(assigns) do
    assigns = assign(assigns, :selected, List.wrap(assigns.field.value) |> Enum.map(&to_string/1))

    ~H"""
    <fieldset class="mb-3">
      <legend :if={@label} class="mb-1.5 text-sm font-semibold">{@label}</legend>
      <input type="hidden" name={@field.name <> "[]"} value="" />
      <div class={["grid gap-1.5", @columns]}>
        <label
          :for={option <- @options}
          class={[
            "flex cursor-pointer items-start gap-2.5 rounded-field border px-3 py-2 text-sm",
            if(option.value in @selected,
              do: "border-primary/70 bg-primary/10",
              else: "border-base-content/15 hover:bg-base-content/5"
            )
          ]}
        >
          <input
            type="checkbox"
            name={@field.name <> "[]"}
            value={option.value}
            checked={option.value in @selected}
            class="checkbox checkbox-primary checkbox-sm mt-0.5"
          />
          <span class="min-w-0">
            <span class="block font-semibold">{option.label}</span>
            <span :if={option[:hint]} class="block text-xs text-base-content/60">{option.hint}</span>
          </span>
        </label>
      </div>
    </fieldset>
    """
  end

  def safe_call(fun, default) do
    fun.()
  catch
    :exit, _ -> default
  end
end
