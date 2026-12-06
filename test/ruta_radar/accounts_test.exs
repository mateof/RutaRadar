defmodule RutaRadar.AccountsTest do
  use RutaRadar.DataCase, async: false

  import RutaRadar.Fixtures

  alias RutaRadar.Accounts
  alias RutaRadar.Auth.Throttle

  setup do
    Throttle.reset("1.2.3.4")
    Throttle.reset("1.2.3.4|ana")
    :ok
  end

  describe "first admin" do
    test "the first account is created as admin" do
      assert {:ok, %{role: "admin"}} =
               Accounts.create_first_admin(%{
                 "username" => "Ana",
                 "password" => "contraseña-larga-1"
               })
    end

    test "usernames are stored in lowercase" do
      {:ok, user} =
        Accounts.create_first_admin(%{"username" => "Ana", "password" => "contraseña-larga-1"})

      assert user.username == "ana"
    end

    test "a second first admin is refused once someone exists" do
      admin_fixture()

      assert Accounts.create_first_admin(%{
               "username" => "otro",
               "password" => "contraseña-larga-1"
             }) ==
               {:error, :already_set_up}
    end

    test "short passwords are rejected" do
      assert {:error, changeset} =
               Accounts.create_first_admin(%{"username" => "ana", "password" => "corta"})

      assert %{password: [_]} = errors_on(changeset)
    end
  end

  describe "password login" do
    setup do
      %{user: user_fixture(%{username: "ana", password: "contraseña-larga-1"})}
    end

    test "the right password returns the user", %{user: user} do
      assert {:ok, %{id: id}} = Accounts.authenticate("ana", "contraseña-larga-1", "1.2.3.4")
      assert id == user.id
    end

    test "a wrong password is refused" do
      assert Accounts.authenticate("ana", "otra-cosa-larga", "1.2.3.4") == {:error, :invalid}
    end

    test "an unknown user is refused the same way" do
      assert Accounts.authenticate("nadie", "contraseña-larga-1", "1.2.3.4") == {:error, :invalid}
    end

    test "a deactivated account cannot log in", %{user: user} do
      user |> Ecto.Changeset.change(active: false) |> Repo.update!()
      assert Accounts.authenticate("ana", "contraseña-larga-1", "1.2.3.4") == {:error, :invalid}
    end

    test "repeated failures lock the account even with the right password" do
      for _ <- 1..8, do: Accounts.authenticate("ana", "mal-mal-mal-mal", "1.2.3.4")

      assert {:error, {:throttled, _}} =
               Accounts.authenticate("ana", "contraseña-larga-1", "1.2.3.4")
    end
  end

  describe "invitations" do
    setup do
      %{admin: admin_fixture()}
    end

    test "an invitation creates an account", %{admin: admin} do
      assert {:ok, %{username: "luis", role: "user"}} =
               accept_invitation(admin, %{
                 "username" => "luis",
                 "password" => "contraseña-larga-1"
               })
    end

    test "an invitation works only once", %{admin: admin} do
      {token, _} = Accounts.create_invitation(admin, %{})

      {:ok, _} =
        Accounts.accept_invitation(token, %{
          "username" => "luis",
          "password" => "contraseña-larga-1"
        })

      assert Accounts.accept_invitation(token, %{
               "username" => "eva",
               "password" => "contraseña-larga-1"
             }) ==
               {:error, :used}
    end

    test "an expired invitation is refused", %{admin: admin} do
      {token, invitation} = Accounts.create_invitation(admin, %{})
      invitation |> Ecto.Changeset.change(expires_at: ~U[2020-01-01 00:00:00Z]) |> Repo.update!()
      assert Accounts.find_invitation(token) == {:error, :expired}
    end

    test "an invented token is invalid" do
      assert Accounts.find_invitation("inventado") == {:error, :invalid}
    end

    test "an admin invitation creates an admin", %{admin: admin} do
      {token, _} = Accounts.create_invitation(admin, %{"role" => "admin"})

      assert {:ok, %{role: "admin"}} =
               Accounts.accept_invitation(token, %{
                 "username" => "eva",
                 "password" => "contraseña-larga-1"
               })
    end
  end

  describe "administration" do
    test "the last admin cannot be demoted" do
      admin = admin_fixture()
      other = admin_fixture()
      {:ok, _} = Accounts.admin_update(admin, other, %{"role" => "user"})
      assert Accounts.admin_update(other, admin, %{"role" => "user"}) == {:error, :last_admin}
    end

    test "an admin cannot change their own account from the user list" do
      admin = admin_fixture()
      assert Accounts.admin_update(admin, admin, %{"active" => "false"}) == {:error, :self}
    end

    test "deleting a user removes their targets" do
      admin = admin_fixture()
      user = user_fixture()
      target = target_fixture(user)
      {:ok, _} = Accounts.delete_user(admin, user)
      assert Repo.get(RutaRadar.Targets.Target, target.id) == nil
    end
  end

  test "the public status page gets a random address and can be turned off" do
    user = user_fixture()
    {:ok, on} = Accounts.toggle_status_page(user)
    {:ok, off} = Accounts.toggle_status_page(on)
    assert {byte_size(on.status_slug), off.status_slug} == {12, nil}
  end
end
