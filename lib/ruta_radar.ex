defmodule RutaRadar do
  def version, do: to_string(Application.spec(:ruta_radar, :vsn) || "dev")
end
