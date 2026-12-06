defmodule RutaRadar.Hayahora do
  use GenServer

  require Logger

  alias RutaRadar.Settings

  @isps ~w(any movistar digi vodafone orange masmovil)
  @refresh :timer.minutes(10)
  @base "https://hayahora.futbol/estado"
  @topic "hayahora"

  def isps, do: @isps

  def isp_label("any"), do: "cualquier operador"
  def isp_label("movistar"), do: "Movistar"
  def isp_label("digi"), do: "DIGI"
  def isp_label("vodafone"), do: "Vodafone"
  def isp_label("orange"), do: "Orange"
  def isp_label("masmovil"), do: "MásMóvil"
  def isp_label(other), do: other

  def subscribe, do: Phoenix.PubSub.subscribe(RutaRadar.PubSub, @topic)

  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  def status do
    case :persistent_term.get(__MODULE__, nil) do
      nil ->
        %{
          enabled: Settings.hayahora_enabled?(),
          ips: MapSet.new(),
          fetched_at: nil,
          error: nil,
          isp: Settings.isp()
        }

      state ->
        state
    end
  end

  def blocked?(ip), do: MapSet.member?(status().ips, ip)

  def refresh, do: GenServer.cast(__MODULE__, :refresh)

  @impl true
  def init(_opts) do
    Settings.subscribe()
    send(self(), :refresh)
    {:ok, %{timer: nil}}
  end

  @impl true
  def handle_cast(:refresh, state), do: handle_info(:refresh, state)

  @impl true
  def handle_info(:refresh, state) do
    if state.timer, do: Process.cancel_timer(state.timer)
    publish(fetch())
    {:noreply, %{state | timer: Process.send_after(self(), :refresh, @refresh)}}
  end

  def handle_info({:settings_saved, _}, state), do: handle_info(:refresh, state)

  def handle_info(_msg, state), do: {:noreply, state}

  defp publish(status) do
    :persistent_term.put(__MODULE__, status)
    Phoenix.PubSub.broadcast(RutaRadar.PubSub, @topic, {:hayahora, status})
  end

  def fetch do
    isp = Settings.isp()

    base = %{
      enabled: Settings.hayahora_enabled?(),
      isp: isp,
      ips: MapSet.new(),
      fetched_at: nil,
      error: nil
    }

    if base.enabled do
      case Req.get("#{@base}/blocked-#{isp}.txt",
             retry: false,
             receive_timeout: 15_000,
             headers: [user_agent: "RutaRadar/#{RutaRadar.version()}"],
             plug: Application.get_env(:ruta_radar, :hayahora_plug)
           ) do
        {:ok, %{status: 200, body: body}} when is_binary(body) ->
          %{base | ips: parse(body), fetched_at: DateTime.utc_now()}

        {:ok, %{status: status}} ->
          %{base | error: "HTTP #{status}"}

        {:error, reason} ->
          Logger.info("hayahora.futbol: #{inspect(reason)}")
          %{base | error: "sin respuesta"}
      end
    else
      base
    end
  end

  def parse(body) do
    body
    |> String.split(["\n", "\r", ",", " "], trim: true)
    |> Enum.filter(&match?({:ok, _}, :inet.parse_strict_address(String.to_charlist(&1))))
    |> MapSet.new()
  end
end
