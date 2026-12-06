defmodule RutaRadar.Scheduler do
  use GenServer

  require Logger

  alias RutaRadar.{Monitor, Settings, Targets}

  @prune_every :timer.hours(24)

  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  def state, do: GenServer.call(__MODULE__, :state)

  def run_now, do: GenServer.cast(__MODULE__, :run_now)

  @impl true
  def init(_opts) do
    Process.send_after(self(), :tick, :timer.seconds(5))
    Process.send_after(self(), :prune, :timer.minutes(2))
    {:ok, %{task: nil, last_round: nil, next_round: nil, timer: nil}}
  end

  @impl true
  def handle_call(:state, _from, state) do
    {:reply,
     %{
       running: not is_nil(state.task),
       last_round: state.last_round,
       next_round: state.next_round
     }, state}
  end

  @impl true
  def handle_cast(:run_now, state), do: handle_info(:tick, state)

  @impl true
  def handle_info(:tick, state) do
    if state.timer, do: Process.cancel_timer(state.timer)
    interval = Settings.interval_seconds()
    timer = Process.send_after(self(), :tick, :timer.seconds(interval))
    next = DateTime.add(DateTime.utc_now(), interval)

    state =
      if state.task do
        state
      else
        Targets.broadcast_global({:round_started, next})
        task = Task.Supervisor.async_nolink(RutaRadar.TaskSupervisor, &Monitor.round/0)
        %{state | task: task.ref}
      end

    {:noreply, %{state | timer: timer, next_round: next}}
  end

  def handle_info({ref, _result}, %{task: ref} = state) do
    Process.demonitor(ref, [:flush])
    finish(state)
  end

  def handle_info({:DOWN, ref, :process, _pid, reason}, %{task: ref} = state) do
    Logger.error("Monitoring round crashed: #{inspect(reason)}")
    finish(state)
  end

  def handle_info(:prune, state) do
    removed = Targets.prune(Settings.retention_days())
    if removed > 0, do: Logger.info("Pruned #{removed} checks")
    Process.send_after(self(), :prune, @prune_every)
    {:noreply, state}
  end

  def handle_info(_msg, state), do: {:noreply, state}

  defp finish(state) do
    now = DateTime.utc_now()
    Targets.broadcast_global({:round_finished, now})
    {:noreply, %{state | task: nil, last_round: now}}
  end
end
