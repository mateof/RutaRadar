defmodule RutaRadar.TelegramChatsTest do
  use RutaRadar.DataCase, async: false

  import RutaRadar.Fixtures

  alias RutaRadar.Telegram.{Chats, LinkCode}

  setup do
    %{user: user_fixture()}
  end

  defp info(chat_id), do: %{chat_id: chat_id, username: "ana", first_name: "Ana"}

  test "a code links the chat to the user that created it", %{user: user} do
    {code, _} = Chats.create_code(user)
    {:ok, chat} = Chats.redeem(code, info(42))
    assert chat.user_id == user.id
  end

  test "codes are case insensitive", %{user: user} do
    {code, _} = Chats.create_code(user)
    assert {:ok, _} = Chats.redeem(String.downcase(code), info(42))
  end

  test "a code works only once", %{user: user} do
    {code, _} = Chats.create_code(user)
    {:ok, _} = Chats.redeem(code, info(42))
    assert Chats.redeem(code, info(43)) == {:error, :used}
  end

  test "an expired code is refused", %{user: user} do
    {code, _} = Chats.create_code(user)
    Repo.update_all(LinkCode, set: [expires_at: ~U[2020-01-01 00:00:00Z]])
    assert Chats.redeem(code, info(42)) == {:error, :expired}
  end

  test "each user only sees their own chats", %{user: user} do
    {code, _} = Chats.create_code(user)
    {:ok, _} = Chats.redeem(code, info(42))
    assert Chats.list(user_fixture()) == []
  end

  test "linking the same chat from another account moves it there", %{user: user} do
    other = user_fixture()
    {code, _} = Chats.create_code(user)
    {:ok, _} = Chats.redeem(code, info(42))
    {code, _} = Chats.create_code(other)
    {:ok, chat} = Chats.redeem(code, info(42))
    assert chat.user_id == other.id
  end

  test "a chat can be unlinked from Telegram", %{user: user} do
    {code, _} = Chats.create_code(user)
    {:ok, _} = Chats.redeem(code, info(42))
    {:ok, _} = Chats.revoke_chat(42)
    assert Chats.list(user) == []
  end
end
