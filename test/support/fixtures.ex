defmodule RutaRadar.Fixtures do
  alias RutaRadar.{Accounts, Repo, Targets}
  alias RutaRadar.Accounts.User

  def user_fixture(attrs \\ %{}) do
    role = Map.get(attrs, :role, "user")
    username = Map.get(attrs, :username, "user#{System.unique_integer([:positive])}")

    %User{role: role}
    |> User.registration_changeset(%{
      "username" => username,
      "password" => Map.get(attrs, :password, "contraseña-larga-1"),
      "email" => Map.get(attrs, :email)
    })
    |> Repo.insert!()
  end

  def admin_fixture(attrs \\ %{}), do: user_fixture(Map.put(attrs, :role, "admin"))

  def target_fixture(%User{} = user, attrs \\ %{}) do
    {:ok, target} =
      Targets.create(
        user,
        Map.merge(%{"name" => "Música", "host" => "musica.example.com"}, attrs)
      )

    target
  end

  def route(ip, verdict, source \\ "dns") do
    base = %{
      "ip" => ip,
      "source" => source,
      "label" => if(source == "dns", do: "DNS", else: "Control")
    }

    case verdict do
      "ok" ->
        Map.merge(base, %{
          "tcp" => "ok",
          "tls" => "ok",
          "status" => 200,
          "verdict" => "ok",
          "colo" => "MAD"
        })

      "origin" ->
        Map.merge(base, %{
          "tcp" => "ok",
          "tls" => "ok",
          "status" => 530,
          "error_code" => "1033",
          "verdict" => "origin"
        })

      "blocked" ->
        Map.merge(base, %{"tcp" => "timeout", "verdict" => "blocked"})
    end
  end

  def check_data(routes, extra \\ %{}) do
    Map.merge(
      %{
        "target" => %{"host" => "musica.example.com"},
        "connection" => %{"online" => true, "trace" => %{"ip" => "203.0.113.7"}},
        "dns" => %{"state" => "ok", "ips" => Enum.map(routes, & &1["ip"])},
        "routes" => routes,
        "hayahora" => %{"listed" => []}
      },
      extra
    )
  end

  def accept_invitation(admin, attrs) do
    {token, _} = Accounts.create_invitation(admin, %{"note" => "prueba"})
    Accounts.accept_invitation(token, attrs)
  end
end
