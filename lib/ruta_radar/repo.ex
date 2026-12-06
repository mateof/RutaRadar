defmodule RutaRadar.Repo do
  use Ecto.Repo,
    otp_app: :ruta_radar,
    adapter: Ecto.Adapters.SQLite3
end
