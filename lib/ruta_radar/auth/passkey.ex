defmodule RutaRadar.Auth.Passkey do
  use Ecto.Schema

  import Ecto.Changeset

  schema "passkeys" do
    belongs_to :user, RutaRadar.Accounts.User
    field :name, :string
    field :credential_id, :binary
    field :cose_key, :binary
    field :sign_count, :integer, default: 0
    field :aaguid, :binary
    field :last_used_at, :utc_datetime

    timestamps(type: :utc_datetime)
  end

  def changeset(passkey, attrs) do
    passkey
    |> cast(attrs, [:name, :credential_id, :cose_key, :sign_count, :aaguid, :user_id])
    |> update_change(:name, &String.trim/1)
    |> validate_required([:name, :credential_id, :cose_key, :user_id])
    |> validate_length(:name, min: 1, max: 60)
    |> unique_constraint(:credential_id)
  end
end
