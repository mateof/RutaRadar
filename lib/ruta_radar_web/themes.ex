defmodule RutaRadarWeb.Themes do
  @themes [
    %{
      id: "system",
      name: "Sistema",
      hint: "Autovía de noche, Carretera de día",
      preview: "autovia"
    },
    %{
      id: "autovia",
      name: "Autovía",
      hint: "Azul de cartel y señales luminosas",
      preview: "autovia"
    },
    %{
      id: "carretera",
      name: "Carretera",
      hint: "Claro, verde de carretera nacional",
      preview: "carretera"
    },
    %{
      id: "noche",
      name: "Noche",
      hint: "Negro profundo con pilotos encendidos",
      preview: "noche"
    },
    %{
      id: "papel",
      name: "Papel",
      hint: "Tinta sobre blanco, bueno para imprimir",
      preview: "papel"
    },
    %{
      id: "contraste",
      name: "Alto contraste",
      hint: "Amarillo sobre negro, bordes gruesos",
      preview: "contraste"
    }
  ]

  @effects [
    %{id: "full", name: "Completos", hint: "Rutas en movimiento y pilotos parpadeantes"},
    %{id: "subtle", name: "Sutiles", hint: "Solo transiciones al abrir"},
    %{id: "off", name: "Ninguno", hint: "Sin movimiento"}
  ]

  def all, do: @themes
  def effects, do: @effects
end
