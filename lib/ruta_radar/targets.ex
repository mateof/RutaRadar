defmodule RutaRadar.Targets do
  import Ecto.Query

  alias RutaRadar.Repo
  alias RutaRadar.Accounts.User
  alias RutaRadar.Targets.{Check, Incident, Target}

  @topic "targets"

  def subscribe_signals, do: Phoenix.PubSub.subscribe(RutaRadar.PubSub, "signals")
  def subscribe(%User{id: id}), do: Phoenix.PubSub.subscribe(RutaRadar.PubSub, "#{@topic}:#{id}")

  def broadcast(%Target{user_id: user_id}, message),
    do: Phoenix.PubSub.broadcast(RutaRadar.PubSub, "#{@topic}:#{user_id}", message)

  def broadcast_global(message),
    do: Phoenix.PubSub.broadcast(RutaRadar.PubSub, "signals", message)

  def list(%User{id: user_id}),
    do:
      Repo.all(from t in Target, where: t.user_id == ^user_id, order_by: [asc: t.name, asc: t.id])

  def list_enabled do
    Repo.all(
      from t in Target,
        join: u in assoc(t, :user),
        where: t.enabled and u.active,
        order_by: t.id
    )
  end

  def list_public(%User{id: user_id}),
    do: Repo.all(from t in Target, where: t.user_id == ^user_id and t.public, order_by: t.name)

  def get(%User{id: user_id}, id), do: Repo.get_by(Target, id: id, user_id: user_id)

  def get!(id), do: Repo.get!(Target, id)

  def count, do: Repo.aggregate(Target, :count)

  def change(%Target{} = target, attrs \\ %{}), do: Target.changeset(target, attrs)

  def create(%User{id: user_id}, attrs) do
    %Target{user_id: user_id}
    |> Target.changeset(attrs)
    |> Repo.insert()
    |> tap_ok(&broadcast(&1, {:target_saved, &1}))
  end

  def update(%Target{} = target, attrs) do
    target
    |> Target.changeset(attrs)
    |> Repo.update()
    |> tap_ok(&broadcast(&1, {:target_saved, &1}))
  end

  def delete(%Target{} = target) do
    target |> Repo.delete() |> tap_ok(&broadcast(&1, {:target_deleted, &1}))
  end

  def save_result(%Target{} = target, attrs) do
    target |> Ecto.Changeset.change(attrs) |> Repo.update!()
  end

  defp tap_ok({:ok, value} = result, fun) do
    fun.(value)
    result
  end

  defp tap_ok(other, _fun), do: other

  def last_hash(target_id) do
    query =
      if target_id,
        do: from(c in Check, where: c.target_id == ^target_id),
        else: from(c in Check, where: is_nil(c.target_id))

    Repo.one(from c in query, order_by: [desc: c.id], limit: 1, select: c.hash)
  end

  def latest_check(%Target{id: id}),
    do: Repo.one(from c in Check, where: c.target_id == ^id, order_by: [desc: c.id], limit: 1)

  def latest_connection_check,
    do: Repo.one(from c in Check, where: is_nil(c.target_id), order_by: [desc: c.id], limit: 1)

  def checks(target_id, from, to) do
    query =
      from c in Check,
        where: c.at >= ^from and c.at <= ^to,
        order_by: [asc: c.id]

    query =
      if target_id,
        do: where(query, [c], c.target_id == ^target_id),
        else: where(query, [c], is_nil(c.target_id))

    Repo.all(query)
  end

  def timeline(%Target{id: id}, hours \\ 24) do
    since = DateTime.add(DateTime.utc_now(), -hours * 3600)

    Repo.all(
      from c in Check,
        where: c.target_id == ^id and c.at >= ^since,
        order_by: [asc: c.at],
        select: {c.at, c.status}
    )
  end

  def bucketed_timeline(%Target{} = target, hours \\ 24, buckets \\ 96) do
    now = DateTime.utc_now()
    size = div(hours * 3600, buckets)
    start = DateTime.add(now, -hours * 3600)

    grouped =
      target
      |> timeline(hours)
      |> Enum.group_by(
        fn {at, _} -> min(div(DateTime.diff(at, start), size), buckets - 1) end,
        &elem(&1, 1)
      )

    for i <- 0..(buckets - 1) do
      statuses = Map.get(grouped, i, [])
      at = DateTime.add(start, i * size)
      %{at: at, status: worst(statuses)}
    end
  end

  @rank %{
    "offline" => 1,
    "ok" => 2,
    "partial" => 3,
    "origin_down" => 4,
    "dns_error" => 4,
    "dns_blocked" => 5,
    "down" => 5,
    "blocked" => 6
  }

  def worst([]), do: nil
  def worst(statuses), do: Enum.max_by(statuses, &Map.get(@rank, &1, 0))

  def uptime(%Target{id: id}, days \\ 30) do
    since = DateTime.add(DateTime.utc_now(), -days * 86_400)

    rows =
      Repo.all(
        from c in Check,
          where: c.target_id == ^id and c.at >= ^since and c.status != "offline",
          group_by: c.status,
          select: {c.status, count(c.id)}
      )

    total = rows |> Enum.map(&elem(&1, 1)) |> Enum.sum()
    ok = rows |> Enum.find_value(0, fn {s, n} -> s == "ok" && n end)
    if total == 0, do: nil, else: Float.round(ok * 100 / total, 2)
  end

  def heatmap(target_ids, days \\ 90) when is_list(target_ids) do
    since = DateTime.add(DateTime.utc_now(), -days * 86_400)
    offset = RutaRadar.Local.offset()

    Repo.all(
      from i in Incident,
        where: i.target_id in ^target_ids and i.started_at >= ^since and i.checks_count >= 2,
        select: {i.started_at, i.ended_at}
    )
    |> Enum.flat_map(fn {started, ended} ->
      hours_between(started, ended || DateTime.utc_now(), offset)
    end)
    |> Enum.frequencies()
  end

  defp hours_between(started, ended, offset) do
    first = DateTime.add(started, offset) |> DateTime.truncate(:second)
    last = DateTime.add(ended, offset)
    count = max(div(DateTime.diff(last, first), 3600), 0)

    for step <- 0..min(count, 24 * 14) do
      local = DateTime.add(first, step * 3600)
      {Date.day_of_week(DateTime.to_date(local)), local.hour}
    end
    |> Enum.uniq()
  end

  def open_incident(target_id) do
    query =
      if target_id,
        do: from(i in Incident, where: i.target_id == ^target_id),
        else: from(i in Incident, where: is_nil(i.target_id))

    Repo.one(from i in query, where: is_nil(i.ended_at), order_by: [desc: i.id], limit: 1)
  end

  def list_incidents(%User{id: user_id}, opts \\ []) do
    limit = opts[:limit] || 100

    query =
      from i in Incident,
        left_join: t in assoc(i, :target),
        where: t.user_id == ^user_id or is_nil(i.target_id),
        order_by: [desc: i.started_at, desc: i.id],
        limit: ^limit,
        preload: [target: t]

    query =
      case opts[:target_id] do
        nil -> query
        id -> where(query, [i], i.target_id == ^id)
      end

    query =
      if opts[:confirmed], do: where(query, [i], i.checks_count >= 2), else: query

    Repo.all(query)
  end

  def get_incident(%User{id: user_id}, id) do
    Repo.one(
      from i in Incident,
        left_join: t in assoc(i, :target),
        where: i.id == ^id and (t.user_id == ^user_id or is_nil(i.target_id)),
        preload: [target: t]
    )
  end

  def incidents_between(target_ids, from, to, include_connection \\ true) do
    query =
      from i in Incident,
        where: i.started_at <= ^to and (is_nil(i.ended_at) or i.ended_at >= ^from),
        order_by: [asc: i.started_at]

    query =
      if include_connection,
        do: where(query, [i], i.target_id in ^target_ids or is_nil(i.target_id)),
        else: where(query, [i], i.target_id in ^target_ids)

    Repo.all(query)
  end

  def prune(days) do
    cutoff = DateTime.add(DateTime.utc_now(), -days * 86_400)
    {count, _} = Repo.delete_all(from c in Check, where: c.at < ^cutoff)
    count
  end
end
