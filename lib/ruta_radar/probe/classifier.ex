defmodule RutaRadar.Probe.Classifier do
  @bad ~w(blocked partial down origin_down dns_blocked dns_error)

  @labels %{
    "ok" => "Accesible",
    "partial" => "Bloqueo parcial",
    "blocked" => "Ruta bloqueada",
    "down" => "Inaccesible",
    "origin_down" => "Servicio caído",
    "dns_blocked" => "DNS bloqueado",
    "dns_error" => "DNS sin respuesta",
    "offline" => "Sin conexión",
    "pending" => "Pendiente"
  }

  def bad, do: @bad
  def bad?(status), do: status in @bad
  def label(status), do: Map.get(@labels, status, status || "Pendiente")
  def statuses, do: Map.keys(@labels)

  def classify(%{"online" => false}, _dns, _routes),
    do: {"offline", "Tu conexión a Internet no responde: no se comprueba nada más."}

  def classify(_baseline, %{"state" => "blocked"}, _routes),
    do:
      {"dns_blocked",
       "Tu DNS no resuelve el nombre, pero los DNS cifrados (DoH) sí: el bloqueo está en la resolución."}

  def classify(_baseline, %{"state" => "tampered"}, _routes),
    do:
      {"dns_blocked",
       "Tu DNS devuelve una dirección privada o falsa; los DNS cifrados devuelven la real."}

  def classify(_baseline, %{"state" => "failed"}, _routes),
    do: {"dns_error", "Ningún DNS resuelve el nombre: revisa que exista el registro."}

  def classify(_baseline, _dns, routes) do
    own = Enum.filter(routes, &(&1["source"] == "dns"))
    fixed = Enum.filter(routes, &(&1["source"] == "fixed"))
    own_ok = Enum.filter(own, &(&1["verdict"] == "ok"))
    own_origin = Enum.filter(own, &(&1["verdict"] == "origin"))
    own_blocked = Enum.filter(own, &(&1["verdict"] == "blocked"))
    fixed_reached = Enum.filter(fixed, &(&1["verdict"] in ["ok", "origin"]))
    fixed_ok = Enum.filter(fixed, &(&1["verdict"] == "ok"))

    cond do
      own == [] ->
        {"dns_error", "El DNS no devolvió ninguna dirección."}

      own_blocked == [] and own_origin == [] ->
        {"ok", "Todas las rutas responden (#{length(own_ok)}/#{length(own)})."}

      own_ok != [] ->
        {"partial",
         "#{length(own_blocked) + length(own_origin)} de #{length(own)} direcciones no responden: #{ips(own_blocked ++ own_origin)}."}

      own_blocked == [] ->
        {"origin_down",
         "La red llega a #{ips(own_origin)}, pero el servicio responde con error #{codes(own_origin)}."}

      fixed_ok != [] ->
        {"blocked",
         "No hay conexión con #{ips(own_blocked)}, pero el servicio responde por #{ips(fixed_ok)}: la ruta está bloqueada, el servicio funciona."}

      fixed_reached != [] ->
        {"blocked",
         "No hay conexión con #{ips(own_blocked)}; por #{ips(fixed_reached)} se llega a la red pero el servicio da error #{codes(fixed_reached)}."}

      own_origin != [] ->
        {"origin_down", "El servicio responde con error #{codes(own_origin)}."}

      fixed == [] ->
        {"down", "Ninguna dirección responde (#{ips(own_blocked)})."}

      true ->
        {"down", "No responde ninguna ruta, ni las propias ni las de control."}
    end
  end

  defp ips(routes), do: routes |> Enum.map(& &1["ip"]) |> Enum.join(", ")

  defp codes(routes) do
    routes
    |> Enum.map(&(&1["error_code"] || &1["status"]))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.join("/")
  end
end
