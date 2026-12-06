defmodule RutaRadarWeb.SessionController do
  use RutaRadarWeb, :controller

  alias RutaRadar.{Accounts, Auth}
  alias RutaRadar.Accounts.User
  alias RutaRadar.Auth.Passkeys

  @challenge_key "passkey_challenge"
  @challenge_seconds 300

  def new(conn, params) do
    return_to = Auth.safe_return_to(params["return_to"])

    cond do
      not Accounts.any_user?() -> redirect(conn, to: ~p"/setup")
      Auth.current_user(get_session(conn)) -> redirect(conn, to: return_to)
      true -> render_login(conn, return_to, nil, nil, 200)
    end
  end

  def create(conn, %{"username" => username, "password" => password} = params) do
    return_to = Auth.safe_return_to(params["return_to"])

    case Accounts.authenticate(username, password, client(conn)) do
      {:ok, user} ->
        conn |> sign_in(user) |> redirect(to: return_to)

      {:error, {:throttled, seconds}} ->
        render_login(
          conn,
          return_to,
          username,
          "Demasiados intentos fallidos. Prueba de nuevo en #{div(seconds + 59, 60)} min o entra con una passkey.",
          429
        )

      {:error, :invalid} ->
        render_login(conn, return_to, username, "Usuario o contraseña incorrectos.", 401)
    end
  end

  def create(conn, params),
    do: create(conn, Map.merge(%{"username" => "", "password" => ""}, params))

  def setup(conn, _params) do
    if Accounts.any_user?(),
      do: redirect(conn, to: ~p"/login"),
      else: render_page(conn, :setup, "Primer arranque", values: %{}, errors: %{}, error: nil)
  end

  def create_admin(conn, params) do
    case Accounts.create_first_admin(params) do
      {:ok, user} ->
        conn
        |> sign_in(user)
        |> put_flash(:info, "Cuenta creada. Añade el primer servicio que quieras vigilar.")
        |> redirect(to: ~p"/")

      {:error, :already_set_up} ->
        redirect(conn, to: ~p"/login")

      {:error, %Ecto.Changeset{} = changeset} ->
        render_page(conn, :setup, "Primer arranque",
          values: Map.delete(params, "password"),
          errors: errors(changeset),
          error: nil,
          status: 422
        )
    end
  end

  def invitation(conn, %{"token" => token}) do
    case Accounts.find_invitation(token) do
      {:ok, invitation} ->
        render_page(conn, :invitation, "Invitación",
          token: token,
          valid: true,
          values: %{},
          errors: %{},
          error: nil,
          subtitle: invitation_subtitle(invitation)
        )

      {:error, reason} ->
        render_page(conn, :invitation, "Invitación",
          token: token,
          valid: false,
          values: %{},
          errors: %{},
          error: invitation_error(reason),
          subtitle: nil,
          status: 410
        )
    end
  end

  def accept_invitation(conn, %{"token" => token} = params) do
    case Accounts.accept_invitation(token, params) do
      {:ok, user} ->
        conn
        |> sign_in(user)
        |> put_flash(:info, "Bienvenido. Añade el primer servicio que quieras vigilar.")
        |> redirect(to: ~p"/")

      {:error, %Ecto.Changeset{} = changeset} ->
        render_page(conn, :invitation, "Invitación",
          token: token,
          valid: true,
          values: Map.delete(params, "password"),
          errors: errors(changeset),
          error: nil,
          subtitle: "Elige tu usuario y contraseña.",
          status: 422
        )

      {:error, reason} ->
        render_page(conn, :invitation, "Invitación",
          token: token,
          valid: false,
          values: %{},
          errors: %{},
          error: invitation_error(reason),
          subtitle: nil,
          status: 410
        )
    end
  end

  def passkey_options(conn, _params) do
    case Passkeys.authentication_challenge(timeout: @challenge_seconds) do
      {:ok, challenge} ->
        conn
        |> put_session(@challenge_key, %{
          "bytes" => Base.url_encode64(challenge.bytes, padding: false),
          "at" => challenge.issued_at
        })
        |> json(%{
          challenge: Base.url_encode64(challenge.bytes, padding: false),
          rpId: challenge.rp_id,
          allowCredentials: [],
          userVerification: challenge.user_verification,
          timeout: @challenge_seconds * 1000
        })

      {:error, reason} ->
        conn |> put_status(409) |> json(%{error: describe(reason)})
    end
  end

  def passkey_verify(conn, params) do
    stored = get_session(conn, @challenge_key)
    conn = delete_session(conn, @challenge_key)

    with %{"bytes" => bytes, "at" => at} <- stored,
         {:ok, challenge} <- rebuild_challenge(bytes, at),
         {:ok, raw_id} <- decode(params["rawId"]),
         {:ok, auth_data} <- decode(params["authenticatorData"]),
         {:ok, signature} <- decode(params["signature"]),
         {:ok, client_data} <- decode(params["clientDataJSON"]),
         {:ok, passkey} <-
           Passkeys.authenticate(raw_id, auth_data, signature, client_data, challenge),
         %User{active: true} = user <- Accounts.get_user(passkey.user_id) do
      conn
      |> sign_in(user)
      |> json(%{redirect: Auth.safe_return_to(params["return_to"])})
    else
      _ -> conn |> put_status(401) |> json(%{error: "No se pudo verificar la passkey."})
    end
  end

  def delete(conn, _params) do
    if live_socket_id = get_session(conn, :live_socket_id) do
      RutaRadarWeb.Endpoint.broadcast(live_socket_id, "disconnect", %{})
    end

    conn
    |> configure_session(drop: true)
    |> redirect(to: ~p"/login")
  end

  defp rebuild_challenge(bytes, at) do
    with {:ok, raw} <- Base.url_decode64(bytes, padding: false),
         {:ok, challenge} <-
           Passkeys.authentication_challenge(bytes: raw, timeout: @challenge_seconds) do
      {:ok, %{challenge | issued_at: at}}
    end
  end

  defp decode(value) when is_binary(value), do: Base.url_decode64(value, padding: false)
  defp decode(_), do: :error

  defp sign_in(conn, %User{} = user) do
    Accounts.touch_login(user)

    conn
    |> configure_session(renew: true)
    |> put_session(Auth.session_key(), Auth.now())
    |> put_session(Auth.user_key(), user.id)
    |> put_session(
      :live_socket_id,
      "user_socket:#{user.id}:" <> Base.url_encode64(:crypto.strong_rand_bytes(12))
    )
  end

  defp render_login(conn, return_to, username, error, status) do
    render_page(conn, :new, "Entrar",
      return_to: return_to,
      username: username,
      error: error,
      passkey_origin: passkey_origin(),
      status: status
    )
  end

  defp render_page(conn, template, title, assigns) do
    {status, assigns} = Keyword.pop(assigns, :status, 200)

    conn
    |> put_status(status)
    |> put_layout(false)
    |> put_root_layout(html: {RutaRadarWeb.Layouts, :root})
    |> render(template, [page_title: title] ++ assigns)
  end

  defp passkey_origin do
    with true <- Passkeys.any?(),
         {:ok, rp} <- Passkeys.relying_party() do
      rp.origin
    else
      _ -> nil
    end
  end

  defp errors(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {msg, opts} ->
      Enum.reduce(opts, msg, fn {key, value}, acc ->
        String.replace(acc, "%{#{key}}", to_string(value))
      end)
    end)
  end

  defp invitation_subtitle(invitation) do
    role = if invitation.role == "admin", do: " como administrador", else: ""
    "Elige tu usuario y contraseña para entrar#{role}."
  end

  defp invitation_error(:expired), do: "La invitación ha caducado. Pide otra."
  defp invitation_error(:used), do: "Esta invitación ya se usó."
  defp invitation_error(_), do: "La invitación no es válida."

  defp client(conn), do: conn.remote_ip |> :inet.ntoa() |> to_string()

  defp describe(:no_public_url), do: "Configura la dirección pública para usar passkeys."
  defp describe(:insecure), do: "Las passkeys necesitan una dirección pública con https."
  defp describe(:ip_address), do: "Las passkeys necesitan un nombre de dominio, no una IP."
  defp describe(other), do: inspect(other)
end
