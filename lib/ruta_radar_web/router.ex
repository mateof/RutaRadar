defmodule RutaRadarWeb.Router do
  use RutaRadarWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {RutaRadarWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers, %{"referrer-policy" => "same-origin"}
  end

  pipeline :passkey_api do
    plug :accepts, ["json"]
    plug :fetch_session
    plug :protect_from_forgery
  end

  pipeline :authenticated do
    plug RutaRadarWeb.Plugs.RequireAuth
  end

  scope "/", RutaRadarWeb do
    pipe_through :browser

    get "/login", SessionController, :new
    post "/login", SessionController, :create
    delete "/logout", SessionController, :delete
    get "/setup", SessionController, :setup
    post "/setup", SessionController, :create_admin
    get "/invitacion/:token", SessionController, :invitation
    post "/invitacion/:token", SessionController, :accept_invitation
    get "/estado/:slug", StatusPageController, :show
  end

  scope "/login/passkey", RutaRadarWeb do
    pipe_through :passkey_api

    post "/options", SessionController, :passkey_options
    post "/", SessionController, :passkey_verify
  end

  scope "/", RutaRadarWeb do
    pipe_through [:browser, :authenticated]

    get "/informes/:id/descargar", ReportController, :download
    get "/informes/:id/ver", ReportController, :view
    get "/objetivos/:id/comprobaciones.csv", ReportController, :csv

    live_session :authenticated, on_mount: RutaRadarWeb.LiveAuth do
      live "/", DashboardLive, :index
      live "/objetivos/nuevo", TargetLive.Form, :new
      live "/objetivos/:id", TargetLive.Show, :show
      live "/objetivos/:id/editar", TargetLive.Form, :edit
      live "/incidentes", IncidentLive.Index, :index
      live "/incidentes/:id", IncidentLive.Show, :show
      live "/informes", ReportLive, :index
      live "/ajustes", SettingsLive, :index
    end

    live_session :admin, on_mount: [RutaRadarWeb.LiveAuth, {RutaRadarWeb.LiveAuth, :admin}] do
      live "/admin/usuarios", Admin.UsersLive, :index
      live "/admin/servidor", Admin.ServerLive, :index
    end
  end

  if Application.compile_env(:ruta_radar, :dev_routes) do
    scope "/dev" do
      pipe_through [:browser, :authenticated]

      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end
end
