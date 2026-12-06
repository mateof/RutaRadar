defmodule RutaRadar.Accounts.Invitation do
  use Ecto.Schema

  schema "invitations" do
    field :token_hash, :string
    field :note, :string
    field :role, :string, default: "user"
    field :expires_at, :utc_datetime
    field :used_at, :utc_datetime

    belongs_to :created_by, RutaRadar.Accounts.User
    belongs_to :used_by, RutaRadar.Accounts.User

    timestamps(type: :utc_datetime, updated_at: false)
  end
end
