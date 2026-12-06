defmodule RutaRadar.Telegram.Chats do
  import Ecto.Query

  alias RutaRadar.Repo
  alias RutaRadar.Accounts.User
  alias RutaRadar.Telegram.{Chat, LinkCode}

  @alphabet ~c"ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
  @ttl_seconds 600
  @topic "telegram_chats"

  def subscribe, do: Phoenix.PubSub.subscribe(RutaRadar.PubSub, @topic)

  def list(%User{id: user_id}),
    do: Repo.all(from c in Chat, where: c.active and c.user_id == ^user_id, order_by: c.linked_at)

  def list_all,
    do: Repo.all(from c in Chat, where: c.active, preload: :user, order_by: c.linked_at)

  def get_by_chat_id(chat_id) do
    Repo.one(
      from c in Chat,
        join: u in assoc(c, :user),
        where: c.chat_id == ^to_string(chat_id) and c.active and u.active,
        preload: [user: u]
    )
  end

  def linked?(chat_id), do: not is_nil(get_by_chat_id(chat_id))

  def revoke(%User{id: user_id}, id) do
    with %Chat{} = chat <- Repo.get_by(Chat, id: id, user_id: user_id),
         {:ok, chat} <- chat |> Chat.changeset(%{active: false}) |> Repo.update() do
      broadcast({:chat_revoked, chat})
      {:ok, chat}
    else
      nil -> {:error, :not_found}
      error -> error
    end
  end

  def revoke_chat(chat_id) do
    case get_by_chat_id(chat_id) do
      nil -> {:error, :not_found}
      chat -> revoke(chat.user, chat.id)
    end
  end

  def create_code(%User{id: user_id}) do
    code = for _ <- 1..10, into: "", do: <<Enum.random(@alphabet)>>
    expires_at = DateTime.utc_now() |> DateTime.add(@ttl_seconds) |> DateTime.truncate(:second)

    Repo.insert!(%LinkCode{user_id: user_id, code_hash: hash(code), expires_at: expires_at})
    {code, expires_at}
  end

  def redeem(code, %{chat_id: chat_id} = info) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    normalized = code |> String.trim() |> String.upcase()

    Repo.transaction(fn ->
      case Repo.get_by(LinkCode, code_hash: hash(normalized)) do
        nil ->
          Repo.rollback(:invalid)

        %LinkCode{used_at: used} when not is_nil(used) ->
          Repo.rollback(:used)

        %LinkCode{expires_at: expires} = link ->
          if DateTime.compare(expires, now) == :lt, do: Repo.rollback(:expired)

          {claimed, _} =
            Repo.update_all(
              from(l in LinkCode, where: l.id == ^link.id and is_nil(l.used_at)),
              set: [used_at: now, used_by_chat: to_string(chat_id)]
            )

          if claimed == 0, do: Repo.rollback(:used)
          upsert_chat(link.user_id, info, now)
      end
    end)
    |> tap(fn
      {:ok, chat} -> broadcast({:chat_linked, chat})
      _ -> :ok
    end)
  end

  defp upsert_chat(user_id, info, now) do
    attrs = %{
      user_id: user_id,
      chat_id: to_string(info.chat_id),
      username: info[:username],
      first_name: info[:first_name],
      active: true,
      linked_at: now
    }

    (Repo.get_by(Chat, chat_id: attrs.chat_id) || %Chat{})
    |> Chat.changeset(attrs)
    |> Repo.insert_or_update!()
  end

  def ttl_seconds, do: @ttl_seconds

  defp hash(code), do: :crypto.hash(:sha256, code) |> Base.encode16(case: :lower)

  defp broadcast(message), do: Phoenix.PubSub.broadcast(RutaRadar.PubSub, @topic, message)
end
