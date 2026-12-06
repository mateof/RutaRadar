defmodule RutaRadarWeb.StatusPageController do
  use RutaRadarWeb, :controller

  alias RutaRadar.{Accounts, Targets}

  def show(conn, %{"slug" => slug}) do
    case Accounts.get_by_slug(slug) do
      nil ->
        conn |> put_status(404) |> text("Página no encontrada")

      user ->
        targets =
          user
          |> Targets.list_public()
          |> Enum.map(
            &%{
              target: &1,
              buckets: Targets.bucketed_timeline(&1, 24, 48),
              uptime: Targets.uptime(&1, 30)
            }
          )

        conn
        |> put_resp_header("x-robots-tag", "noindex")
        |> put_resp_header("refresh", "120")
        |> put_layout(false)
        |> put_root_layout(html: {RutaRadarWeb.Layouts, :root})
        |> render(:show, page_title: "Estado", owner: user, targets: targets)
    end
  end
end
