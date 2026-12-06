defmodule RutaRadar.Auth do
  alias RutaRadar.Accounts
  alias RutaRadar.Accounts.User

  @max_age 30 * 86_400
  @session_key "auth_at"
  @user_key "user_id"

  def session_key, do: @session_key
  def user_key, do: @user_key
  def max_age, do: @max_age

  def now, do: System.system_time(:second)

  def current_user(session) do
    with at when is_integer(at) <- session[@session_key],
         true <- now() - at < @max_age and at <= now() + 60,
         %User{} = user <- Accounts.get_active_user(session[@user_key]) do
      user
    else
      _ -> nil
    end
  end

  def safe_return_to("/" <> rest = path) do
    if String.starts_with?(rest, ["/", "\\"]) or String.starts_with?(path, "/login"),
      do: "/",
      else: path
  end

  def safe_return_to(_), do: "/"
end
