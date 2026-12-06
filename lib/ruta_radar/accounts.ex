defmodule RutaRadar.Accounts do
  import Ecto.Query

  alias RutaRadar.Repo
  alias RutaRadar.Accounts.{Invitation, Password, User}
  alias RutaRadar.Auth.Throttle

  @invite_days 7
  @topic "accounts"

  def subscribe, do: Phoenix.PubSub.subscribe(RutaRadar.PubSub, @topic)

  def any_user?, do: Repo.exists?(User)

  def get_user(id) when is_integer(id), do: Repo.get(User, id)
  def get_user(_), do: nil

  def get_active_user(id) do
    case get_user(id) do
      %User{active: true} = user -> user
      _ -> nil
    end
  end

  def get_by_username(username) when is_binary(username),
    do: Repo.get_by(User, username: username |> String.trim() |> String.downcase())

  def get_by_slug(slug) when is_binary(slug),
    do: Repo.get_by(User, status_slug: slug, active: true)

  def list_users,
    do: Repo.all(from u in User, order_by: [desc: u.role == "admin", asc: u.username])

  def list_active, do: Repo.all(from u in User, where: u.active)

  def admin_count,
    do: Repo.aggregate(from(u in User, where: u.role == "admin" and u.active), :count)

  def create_first_admin(attrs) do
    Repo.transaction(fn ->
      if any_user?(), do: Repo.rollback(:already_set_up)

      case %User{role: "admin"} |> User.registration_changeset(attrs) |> Repo.insert() do
        {:ok, user} -> user
        {:error, changeset} -> Repo.rollback(changeset)
      end
    end)
  end

  def bootstrap_admin do
    with [username: username, password: password] <-
           Application.get_env(:ruta_radar, :admin_credentials),
         false <- any_user?() do
      create_first_admin(%{"username" => username, "password" => password})
    end
  end

  def authenticate(username, password, client) do
    key = "#{client}|#{String.downcase(to_string(username))}"

    with :ok <- throttle(client),
         :ok <- throttle(key) do
      user = get_by_username(to_string(username))

      if user && user.active && Password.verify(password, user.password_hash) do
        Throttle.reset(key)
        {:ok, user}
      else
        Password.verify(password, nil)
        Throttle.fail(client)
        Throttle.fail(key)
        {:error, :invalid}
      end
    end
  end

  defp throttle(key) do
    case Throttle.check(key) do
      :ok -> :ok
      {:error, seconds} -> {:error, {:throttled, seconds}}
    end
  end

  def touch_login(%User{} = user) do
    user
    |> Ecto.Changeset.change(last_login_at: DateTime.utc_now() |> DateTime.truncate(:second))
    |> Repo.update()
  end

  def change_profile(user, attrs \\ %{}), do: User.profile_changeset(user, attrs)

  def update_profile(user, attrs) do
    user |> User.profile_changeset(attrs) |> Repo.update() |> broadcast(:user_updated)
  end

  def change_password(user, current, attrs) do
    if user.password_hash && !Password.verify(current || "", user.password_hash) do
      {:error,
       user
       |> User.password_changeset(attrs)
       |> Ecto.Changeset.add_error(:current, "no coincide")
       |> Map.put(:action, :update)}
    else
      user |> User.password_changeset(attrs) |> Repo.update()
    end
  end

  def admin_update(%User{} = admin, %User{} = user, attrs) do
    changeset = User.admin_changeset(user, attrs)

    demoting_last_admin? =
      User.admin?(user) and admin_count() <= 1 and
        (Ecto.Changeset.get_change(changeset, :role) == "user" or
           Ecto.Changeset.get_change(changeset, :active) == false)

    cond do
      admin.id == user.id -> {:error, :self}
      demoting_last_admin? -> {:error, :last_admin}
      true -> changeset |> Repo.update() |> broadcast(:user_updated)
    end
  end

  def delete_user(%User{} = admin, %User{} = user) do
    cond do
      admin.id == user.id -> {:error, :self}
      User.admin?(user) and admin_count() <= 1 -> {:error, :last_admin}
      true -> user |> Repo.delete() |> broadcast(:user_deleted)
    end
  end

  def toggle_status_page(%User{status_slug: nil} = user) do
    slug = :crypto.strong_rand_bytes(9) |> Base.url_encode64(padding: false)
    user |> User.status_page_changeset(slug) |> Repo.update()
  end

  def toggle_status_page(%User{} = user),
    do: user |> User.status_page_changeset(nil) |> Repo.update()

  def create_invitation(%User{} = admin, attrs) do
    token = :crypto.strong_rand_bytes(24) |> Base.url_encode64(padding: false)
    role = if attrs["role"] == "admin", do: "admin", else: "user"

    expires =
      DateTime.utc_now() |> DateTime.add(@invite_days * 86_400) |> DateTime.truncate(:second)

    {:ok, invitation} =
      Repo.insert(%Invitation{
        token_hash: hash(token),
        note: attrs["note"] |> to_string() |> String.trim() |> String.slice(0, 80),
        role: role,
        created_by_id: admin.id,
        expires_at: expires
      })

    {token, invitation}
  end

  def list_invitations do
    Repo.all(
      from i in Invitation,
        order_by: [desc: i.inserted_at],
        preload: [:used_by, :created_by],
        limit: 30
    )
  end

  def revoke_invitation(id) do
    case Repo.get(Invitation, id) do
      %Invitation{used_at: nil} = invitation -> Repo.delete(invitation)
      _ -> {:error, :not_found}
    end
  end

  def find_invitation(token) when is_binary(token) do
    now = DateTime.utc_now()

    case Repo.get_by(Invitation, token_hash: hash(token)) do
      %Invitation{used_at: nil, expires_at: expires} = invitation ->
        if DateTime.compare(expires, now) == :gt, do: {:ok, invitation}, else: {:error, :expired}

      %Invitation{} ->
        {:error, :used}

      nil ->
        {:error, :invalid}
    end
  end

  def find_invitation(_), do: {:error, :invalid}

  def accept_invitation(token, attrs) do
    Repo.transaction(fn ->
      with {:ok, invitation} <- find_invitation(token),
           {:ok, user} <-
             %User{role: invitation.role} |> User.registration_changeset(attrs) |> Repo.insert() do
        now = DateTime.utc_now() |> DateTime.truncate(:second)

        {1, _} =
          Repo.update_all(
            from(i in Invitation, where: i.id == ^invitation.id and is_nil(i.used_at)),
            set: [used_at: now, used_by_id: user.id]
          )

        user
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  def invite_days, do: @invite_days

  defp hash(token), do: :crypto.hash(:sha256, token) |> Base.encode16(case: :lower)

  defp broadcast({:ok, user} = result, event) do
    Phoenix.PubSub.broadcast(RutaRadar.PubSub, @topic, {event, user})
    result
  end

  defp broadcast(other, _event), do: other
end
