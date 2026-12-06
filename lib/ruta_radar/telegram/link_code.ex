defmodule RutaRadar.Telegram.LinkCode do
  use Ecto.Schema

  schema "telegram_link_codes" do
    belongs_to :user, RutaRadar.Accounts.User
    field :code_hash, :string
    field :expires_at, :utc_datetime
    field :used_at, :utc_datetime
    field :used_by_chat, :string

    timestamps(type: :utc_datetime, updated_at: false)
  end
end
