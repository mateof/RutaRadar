defmodule RutaRadar.Accounts.User do
  use Ecto.Schema

  import Ecto.Changeset

  schema "users" do
    field :username, :string
    field :display_name, :string
    field :email, :string
    field :password_hash, :string, redact: true
    field :password, :string, virtual: true, redact: true
    field :role, :string, default: "user"
    field :active, :boolean, default: true
    field :notify_telegram, :boolean, default: true
    field :notify_email, :boolean, default: false
    field :notify_connection, :boolean, default: true
    field :status_slug, :string
    field :last_login_at, :utc_datetime

    timestamps(type: :utc_datetime)
  end

  def registration_changeset(user, attrs) do
    user
    |> cast(attrs, [:username, :display_name, :email, :password])
    |> validate_required([:username, :password])
    |> normalize_username()
    |> validate_format(:username, ~r/^[a-z0-9._-]{3,32}$/,
      message: "de 3 a 32 letras minúsculas, números, punto, guion o guion bajo"
    )
    |> validate_email()
    |> validate_password()
    |> unique_constraint(:username, message: "ya existe")
  end

  def profile_changeset(user, attrs) do
    user
    |> cast(attrs, [:display_name, :email, :notify_telegram, :notify_email, :notify_connection])
    |> update_change(:display_name, &blank_to_nil/1)
    |> validate_length(:display_name, max: 60)
    |> validate_email()
  end

  def password_changeset(user, attrs) do
    user
    |> cast(attrs, [:password])
    |> validate_required([:password])
    |> validate_password()
  end

  def admin_changeset(user, attrs) do
    user
    |> cast(attrs, [:role, :active])
    |> validate_inclusion(:role, ["admin", "user"])
  end

  def status_page_changeset(user, slug) do
    user
    |> change(status_slug: slug)
    |> unique_constraint(:status_slug)
  end

  defp normalize_username(changeset) do
    update_change(changeset, :username, &(&1 |> String.trim() |> String.downcase()))
  end

  defp validate_email(changeset) do
    changeset
    |> update_change(:email, &blank_to_nil/1)
    |> validate_format(:email, ~r/^[^\s@]+@[^\s@]+\.[^\s@]+$/, message: "no es un correo válido")
    |> validate_length(:email, max: 160)
  end

  defp validate_password(changeset) do
    changeset
    |> validate_length(:password, min: 10, max: 128, message: "entre 10 y 128 caracteres")
    |> then(fn cs ->
      case get_change(cs, :password) do
        nil -> cs
        password -> put_change(cs, :password_hash, RutaRadar.Accounts.Password.hash(password))
      end
    end)
    |> delete_change(:password)
  end

  defp blank_to_nil(nil), do: nil

  defp blank_to_nil(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  def admin?(%__MODULE__{role: "admin"}), do: true
  def admin?(_), do: false

  def label(%__MODULE__{display_name: name}) when is_binary(name) and name != "", do: name
  def label(%__MODULE__{username: username}), do: username
end
