defmodule RutaRadar.Auth.Throttle do
  use GenServer

  @table __MODULE__
  @max_failures 8
  @window_seconds 15 * 60

  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @impl true
  def init(_opts) do
    :ets.new(@table, [:named_table, :public, :set, write_concurrency: true])
    {:ok, nil}
  end

  def check(client) do
    case recent(client) do
      failures when length(failures) >= @max_failures ->
        {:error, max(Enum.min(failures) + @window_seconds - now(), 1)}

      _ ->
        :ok
    end
  end

  def fail(client), do: :ets.insert(@table, {client, [now() | recent(client)]})

  def reset(client), do: :ets.delete(@table, client)

  defp recent(client) do
    cutoff = now() - @window_seconds

    case :ets.lookup(@table, client) do
      [{_, failures}] -> Enum.filter(failures, &(&1 > cutoff))
      [] -> []
    end
  end

  defp now, do: System.system_time(:second)
end
