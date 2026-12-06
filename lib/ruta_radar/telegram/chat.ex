defmodule RutaRadar.Telegram.Chat do
  use Ecto.Schema

  import Ecto.Changeset

  schema "telegram_chats" do
    belongs_to :user, RutaRadar.Accounts.User
    field :chat_id, :string
    field :username, :string
    field :first_name, :string
    field :active, :boolean, default: true
    field :linked_at, :utc_datetime

    timestamps(type: :utc_datetime)
  end

  def changeset(chat, attrs) do
    chat
    |> cast(attrs, [:chat_id, :username, :first_name, :active, :linked_at, :user_id])
    |> validate_required([:chat_id, :user_id])
    |> unique_constraint(:chat_id)
  end

  def label(%__MODULE__{} = chat) do
    name = chat.first_name || chat.chat_id
    if chat.username, do: "#{name} (@#{chat.username})", else: name
  end
end
