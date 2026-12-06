defmodule RutaRadar.Accounts.Password do
  @iterations 120_000
  @length 32

  def hash(password) do
    salt = :crypto.strong_rand_bytes(16)
    digest = derive(password, salt, @iterations)
    "pbkdf2-sha256$#{@iterations}$#{b64(salt)}$#{b64(digest)}"
  end

  def verify(password, "pbkdf2-sha256$" <> rest) when is_binary(password) do
    with [iterations, salt, digest] <- String.split(rest, "$"),
         {iterations, ""} <- Integer.parse(iterations),
         {:ok, salt} <- Base.url_decode64(salt, padding: false),
         {:ok, digest} <- Base.url_decode64(digest, padding: false) do
      Plug.Crypto.secure_compare(derive(password, salt, iterations), digest)
    else
      _ -> false
    end
  end

  def verify(_password, _hash) do
    derive("dummy", "dummy-salt-value", @iterations)
    false
  end

  defp derive(password, salt, iterations),
    do: :crypto.pbkdf2_hmac(:sha256, password, salt, iterations, @length)

  defp b64(bin), do: Base.url_encode64(bin, padding: false)
end
