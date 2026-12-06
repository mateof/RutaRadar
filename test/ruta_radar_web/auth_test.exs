defmodule RutaRadarWeb.AuthTest do
  use RutaRadarWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import RutaRadar.Fixtures

  alias RutaRadar.{Accounts, Settings}
  alias RutaRadar.Auth.{Passkeys, Throttle}
  alias RutaRadar.SoftAuthenticator

  @origin "https://rutaradar.example.es"

  setup do
    Throttle.reset("127.0.0.1")
    Throttle.reset("127.0.0.1|ana")
    :ok
  end

  defp login(conn, password \\ "contraseña-larga-1", return_to \\ "/") do
    post(conn, ~p"/login", %{
      "username" => "ana",
      "password" => password,
      "return_to" => return_to
    })
  end

  describe "first start" do
    test "with no accounts every page leads to the setup", %{conn: conn} do
      assert conn |> get("/") |> redirected_to() == "/setup"
    end

    test "the setup creates the admin and signs in", %{conn: conn} do
      conn = post(conn, ~p"/setup", %{"username" => "ana", "password" => "contraseña-larga-1"})
      assert {redirected_to(conn), Accounts.get_by_username("ana").role} == {"/", "admin"}
    end

    test "the setup is closed once an account exists", %{conn: conn} do
      admin_fixture()
      assert conn |> get("/setup") |> redirected_to() == "/login"
    end

    test "the health check stays open for the container", %{conn: conn} do
      assert conn |> get("/health") |> response(200) == "ok"
    end
  end

  describe "password login" do
    setup do
      %{user: user_fixture(%{username: "ana"})}
    end

    test "pages redirect to the login keeping where the user wanted to go", %{conn: conn} do
      assert conn |> get("/incidentes") |> redirected_to() == "/login?return_to=%2Fincidentes"
    end

    test "the right password signs in and returns to the requested page", %{conn: conn} do
      assert conn |> login("contraseña-larga-1", "/informes") |> redirected_to() == "/informes"
    end

    test "a wrong password is refused without telling which field failed", %{conn: conn} do
      assert conn |> login("otra-contraseña") |> html_response(401) =~
               "Usuario o contraseña incorrectos"
    end

    test "an external return_to is ignored", %{conn: conn} do
      assert conn |> login("contraseña-larga-1", "//evil.example") |> redirected_to() == "/"
    end

    test "logging out drops the session", %{conn: conn} do
      conn = conn |> login() |> recycle() |> delete(~p"/logout") |> recycle()
      assert conn |> get("/") |> redirected_to() =~ "/login"
    end

    test "a live view mounted without session is sent to the login page", %{conn: conn} do
      assert {:error, {:redirect, %{to: "/login" <> _}}} = live(conn, ~p"/")
    end

    test "an admin page is closed to normal users", %{conn: conn} do
      conn = conn |> login() |> recycle()
      assert {:error, {:redirect, %{to: "/"}}} = live(conn, ~p"/admin/usuarios")
    end
  end

  describe "invitations" do
    test "an invitation link opens the sign-up form", %{conn: conn} do
      {token, _} = Accounts.create_invitation(admin_fixture(), %{})
      assert conn |> get(~p"/invitacion/#{token}") |> html_response(200) =~ "Crear mi cuenta"
    end

    test "accepting the invitation creates the account and signs in", %{conn: conn} do
      {token, _} = Accounts.create_invitation(admin_fixture(), %{})

      conn =
        post(conn, ~p"/invitacion/#{token}", %{
          "username" => "luis",
          "password" => "contraseña-larga-1"
        })

      assert redirected_to(conn) == "/"
    end

    test "an invalid invitation explains itself", %{conn: conn} do
      admin_fixture()
      assert conn |> get(~p"/invitacion/inventada") |> html_response(410) =~ "no es válida"
    end
  end

  describe "passkeys" do
    setup do
      {:ok, _} = Settings.save(%{"public_url" => @origin})
      user = user_fixture(%{username: "ana"})
      authenticator = SoftAuthenticator.new(@origin)
      {:ok, challenge} = Passkeys.registration_challenge()
      response = SoftAuthenticator.attestation(authenticator, challenge.bytes)

      {:ok, passkey} =
        Passkeys.register(
          user,
          "Portátil",
          Base.url_decode64!(response["attestationObject"], padding: false),
          Base.url_decode64!(response["clientDataJSON"], padding: false),
          challenge
        )

      %{user: user, authenticator: authenticator, passkey: passkey}
    end

    defp options(conn) do
      conn = post(conn, ~p"/login/passkey/options", %{})
      body = json_response(conn, 200)
      {conn, Base.url_decode64!(body["challenge"], padding: false), body}
    end

    test "the login offers a discoverable passkey without listing credentials", %{conn: conn} do
      {_conn, _challenge, body} = options(conn)
      assert {body["rpId"], body["allowCredentials"]} == {"rutaradar.example.es", []}
    end

    test "a registered passkey signs in its owner", %{conn: conn, authenticator: authenticator} do
      {conn, challenge, _} = options(conn)
      assertion = SoftAuthenticator.assertion(authenticator, challenge)

      conn =
        conn
        |> recycle()
        |> post(~p"/login/passkey", Map.put(assertion, "return_to", "/informes"))

      assert json_response(conn, 200) == %{"redirect" => "/informes"}
    end

    test "a challenge works only once", %{conn: conn, authenticator: authenticator} do
      {conn, challenge, _} = options(conn)
      assertion = SoftAuthenticator.assertion(authenticator, challenge, sign_count: 0)
      conn = conn |> recycle() |> post(~p"/login/passkey", assertion)
      assert json_response(conn |> recycle() |> post(~p"/login/passkey", assertion), 401)
    end

    test "a signature made with a different key is refused", %{
      conn: conn,
      authenticator: authenticator
    } do
      {conn, challenge, _} = options(conn)
      impostor = %{SoftAuthenticator.new(@origin) | credential_id: authenticator.credential_id}

      conn =
        conn
        |> recycle()
        |> post(~p"/login/passkey", SoftAuthenticator.assertion(impostor, challenge))

      assert json_response(conn, 401)
    end

    test "a deactivated user cannot use their passkey", %{
      conn: conn,
      authenticator: authenticator,
      user: user
    } do
      user |> Ecto.Changeset.change(active: false) |> RutaRadar.Repo.update!()
      {conn, challenge, _} = options(conn)

      conn =
        conn
        |> recycle()
        |> post(~p"/login/passkey", SoftAuthenticator.assertion(authenticator, challenge))

      assert json_response(conn, 401)
    end

    test "passkeys need a domain, not an IP address" do
      {:ok, _} = Settings.save(%{"public_url" => "https://192.0.2.10"})
      assert Passkeys.relying_party() == {:error, :ip_address}
    end
  end
end
