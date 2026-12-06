defmodule RutaRadarWeb.Plugs.RequireAuth do
  import Plug.Conn
  import Phoenix.Controller, only: [redirect: 2]

  alias RutaRadar.{Accounts, Auth}

  def init(opts), do: opts

  def call(conn, _opts) do
    case Auth.current_user(get_session(conn)) do
      nil ->
        target =
          if Accounts.any_user?() do
            "/login?" <>
              URI.encode_query(%{
                "return_to" => Auth.safe_return_to(conn.request_path <> query(conn))
              })
          else
            "/setup"
          end

        conn |> redirect(to: target) |> halt()

      user ->
        assign(conn, :current_user, user)
    end
  end

  defp query(%{query_string: ""}), do: ""
  defp query(%{query_string: qs}), do: "?" <> qs
end
