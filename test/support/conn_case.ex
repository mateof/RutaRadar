defmodule RutaRadarWeb.ConnCase do
  use ExUnit.CaseTemplate

  using do
    quote do
      @endpoint RutaRadarWeb.Endpoint

      use RutaRadarWeb, :verified_routes

      import Plug.Conn
      import Phoenix.ConnTest
      import RutaRadarWeb.ConnCase
    end
  end

  setup tags do
    RutaRadar.DataCase.setup_sandbox(tags)
    {:ok, conn: Phoenix.ConnTest.build_conn()}
  end
end
