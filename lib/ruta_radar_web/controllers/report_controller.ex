defmodule RutaRadarWeb.ReportController do
  use RutaRadarWeb, :controller

  alias RutaRadar.{Reports, Targets}

  def download(conn, %{"id" => id}) do
    with report when not is_nil(report) <- Reports.get(conn.assigns.current_user, id),
         true <- File.exists?(Reports.path(report)) do
      send_download(conn, {:file, Reports.path(report)},
        filename: Reports.filename(report),
        content_type: "application/zip"
      )
    else
      _ -> not_found(conn)
    end
  end

  def view(conn, %{"id" => id}) do
    with report when not is_nil(report) <- Reports.get(conn.assigns.current_user, id),
         {:ok, html} <- Reports.read_entry(report, "informe.html") do
      conn
      |> put_resp_header(
        "content-security-policy",
        "default-src 'none'; style-src 'unsafe-inline'; img-src data:; sandbox allow-modals allow-popups"
      )
      |> put_resp_content_type("text/html")
      |> send_resp(200, html)
    else
      _ -> not_found(conn)
    end
  end

  def csv(conn, %{"id" => id} = params) do
    case Targets.get(conn.assigns.current_user, id) do
      nil ->
        not_found(conn)

      target ->
        days =
          params
          |> Map.get("dias", "7")
          |> Integer.parse()
          |> then(fn
            {n, _} -> min(max(n, 1), 365)
            _ -> 7
          end)

        to = DateTime.utc_now()
        from = DateTime.add(to, -days * 86_400)

        rows =
          Targets.checks(target.id, from, to)
          |> Enum.map(fn check ->
            data = Jason.decode!(check.data)

            routes =
              Enum.map_join(data["routes"] || [], " ", fn r -> "#{r["ip"]}=#{r["verdict"]}" end)

            [
              DateTime.to_iso8601(check.at),
              check.status,
              csv_escape(data["reason"]),
              routes,
              check.hash
            ]
            |> Enum.join(",")
          end)

        body = Enum.join(["fecha,estado,diagnostico,rutas,hash" | rows], "\r\n")

        conn
        |> put_resp_content_type("text/csv")
        |> put_resp_header(
          "content-disposition",
          ~s(attachment; filename="rutaradar-#{target.id}-#{days}d.csv")
        )
        |> send_resp(200, body)
    end
  end

  defp csv_escape(nil), do: ""
  defp csv_escape(text), do: ~s("#{String.replace(text, "\"", "\"\"")}")

  defp not_found(conn), do: conn |> put_status(404) |> text("No encontrado")
end
