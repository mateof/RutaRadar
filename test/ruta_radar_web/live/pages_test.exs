defmodule RutaRadarWeb.PagesTest do
  use RutaRadarWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import RutaRadar.Fixtures

  alias RutaRadar.{Accounts, Recorder, Targets}

  defp sign_in(conn, user) do
    RutaRadar.Auth.Throttle.reset("127.0.0.1")
    RutaRadar.Auth.Throttle.reset("127.0.0.1|#{user.username}")

    conn
    |> post(~p"/login", %{"username" => user.username, "password" => "contraseña-larga-1"})
    |> recycle()
  end

  setup %{conn: conn} do
    user = user_fixture()
    %{conn: sign_in(conn, user), user: user}
  end

  describe "status page" do
    test "with nothing watched it invites to add a service", %{conn: conn} do
      {:ok, _view, html} = live(conn, ~p"/")
      assert html =~ "Aún no vigilas nada"
    end

    test "a blocked service shows its diagnosis and route map", %{conn: conn, user: user} do
      target = target_fixture(user)

      {:ok, _} =
        Recorder.record(
          target,
          "blocked",
          "La ruta está bloqueada",
          check_data([route("188.114.96.5", "blocked"), route("104.16.0.1", "ok", "fixed")])
        )

      {:ok, view, _html} = live(conn, ~p"/")
      assert has_element?(view, "#map-#{target.id}")
    end

    test "the headline counts services with problems", %{conn: conn, user: user} do
      target = target_fixture(user)

      {:ok, _} =
        Recorder.record(target, "blocked", "mal", check_data([route("188.114.96.5", "blocked")]))

      {:ok, _view, html} = live(conn, ~p"/")
      assert html =~ "Un servicio con problemas"
    end

    test "other users' services are not listed", %{conn: conn} do
      target_fixture(user_fixture(), %{"name" => "Ajeno"})
      {:ok, _view, html} = live(conn, ~p"/")
      refute html =~ "Ajeno"
    end
  end

  describe "services" do
    test "adding a service saves it and opens its page", %{conn: conn, user: user} do
      {:ok, view, _} = live(conn, ~p"/objetivos/nuevo")

      view
      |> form("#target-form", target: %{host: "https://Musica.Example.com/", name: ""})
      |> render_submit()

      assert [%{host: "musica.example.com", name: "Musica"}] = Targets.list(user)
    end

    test "an invalid address is explained", %{conn: conn} do
      {:ok, view, _} = live(conn, ~p"/objetivos/nuevo")
      html = view |> form("#target-form", target: %{host: "no es un host"}) |> render_change()
      assert html =~ "escribe un nombre como servicio.ejemplo.com"
    end

    test "the service page shows the route table", %{conn: conn, user: user} do
      target = target_fixture(user)
      {:ok, _} = Recorder.record(target, "ok", "bien", check_data([route("188.114.96.5", "ok")]))
      {:ok, _view, html} = live(conn, ~p"/objetivos/#{target.id}")
      assert html =~ "188.114.96.5"
    end

    test "someone else's service page is not found", %{conn: conn} do
      target = target_fixture(user_fixture())
      assert {:error, {:live_redirect, %{to: "/"}}} = live(conn, ~p"/objetivos/#{target.id}")
    end

    test "deleting a service asks in a dialog and removes it", %{conn: conn, user: user} do
      target = target_fixture(user)
      {:ok, view, _} = live(conn, ~p"/objetivos/#{target.id}")
      render_click(view, "delete")
      assert Targets.list(user) == []
    end

    test "the CSV export lists the checks", %{conn: conn, user: user} do
      target = target_fixture(user)
      {:ok, _} = Recorder.record(target, "ok", "bien", check_data([route("188.114.96.5", "ok")]))
      body = conn |> get(~p"/objetivos/#{target.id}/comprobaciones.csv") |> response(200)
      assert body =~ "188.114.96.5=ok"
    end
  end

  describe "incidents" do
    test "confirmed incidents are listed", %{conn: conn, user: user} do
      target = target_fixture(user, %{"name" => "Fotos"})
      data = check_data([route("188.114.96.5", "blocked")])
      {:ok, _} = Recorder.record(target, "blocked", "mal", data)
      {:ok, _} = Recorder.record(target, "blocked", "mal", data)
      {:ok, _view, html} = live(conn, ~p"/incidentes")
      assert html =~ "Fotos"
    end

    test "an incident page shows the failing addresses", %{conn: conn, user: user} do
      target = target_fixture(user)

      {:ok, _} =
        Recorder.record(target, "blocked", "mal", check_data([route("188.114.96.5", "blocked")]))

      incident = Targets.open_incident(target.id)
      {:ok, _view, html} = live(conn, ~p"/incidentes/#{incident.id}")
      assert html =~ "188.114.96.5"
    end
  end

  describe "settings" do
    test "linking Telegram is offered only with a bot configured", %{conn: conn} do
      {:ok, _view, html} = live(conn, ~p"/ajustes")
      assert html =~ "El bot no está configurado"
    end

    test "the public status page can be turned on", %{conn: conn, user: user} do
      {:ok, view, _} = live(conn, ~p"/ajustes")
      render_click(view, "toggle_status_page")
      assert Accounts.get_user(user.id).status_slug
    end

    test "the public status page shows only public services", %{user: user} do
      target_fixture(user, %{"name" => "Visible", "public" => "true"})
      target_fixture(user, %{"name" => "Oculto"})
      {:ok, user} = Accounts.toggle_status_page(user)
      html = build_conn() |> get(~p"/estado/#{user.status_slug}") |> html_response(200)
      assert {html =~ "Visible", html =~ "Oculto"} == {true, false}
    end
  end

  describe "administration" do
    setup %{conn: _conn} do
      admin = admin_fixture()
      %{admin_conn: sign_in(build_conn(), admin)}
    end

    test "an admin creates an invitation link", %{admin_conn: conn} do
      {:ok, view, _} = live(conn, ~p"/admin/usuarios")
      html = view |> form("#invite-form", invite: %{note: "Eva", role: "user"}) |> render_submit()
      assert html =~ "/invitacion/"
    end

    test "the server page saves the check interval", %{admin_conn: conn} do
      {:ok, view, _} = live(conn, ~p"/admin/servidor")
      view |> form("#server-form", app_settings: %{interval_seconds: "300"}) |> render_submit()
      assert RutaRadar.Settings.interval_seconds() == 300
    end

    test "fixed routes must be IP addresses", %{admin_conn: conn} do
      {:ok, view, _} = live(conn, ~p"/admin/servidor")

      html =
        view |> form("#server-form", app_settings: %{fixed_routes: "no-es-ip"}) |> render_submit()

      assert html =~ "no es una IP válida"
    end
  end
end
