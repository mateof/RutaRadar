defmodule RutaRadar.Encrypted do
  use Ecto.Type

  @aad "ruta_radar:v1"

  @impl true
  def type, do: :binary

  @impl true
  def cast(nil), do: {:ok, nil}
  def cast(value) when is_binary(value), do: {:ok, value}
  def cast(_), do: :error

  @impl true
  def dump(nil), do: {:ok, nil}
  def dump(value) when is_binary(value), do: {:ok, encrypt(value)}
  def dump(_), do: :error

  @impl true
  def load(nil), do: {:ok, nil}
  def load(value) when is_binary(value), do: decrypt(value)

  def encrypt(plain) do
    iv = :crypto.strong_rand_bytes(12)
    {cipher, tag} = :crypto.crypto_one_time_aead(:aes_256_gcm, key(), iv, plain, @aad, true)
    <<1, iv::binary-size(12), tag::binary-size(16), cipher::binary>>
  end

  def decrypt(value) do
    Enum.find_value([key() | legacy_keys()], :error, &decrypt_with(value, &1))
  end

  def current_key?(value), do: decrypt_with(value, key()) != nil

  defp decrypt_with(<<1, iv::binary-size(12), tag::binary-size(16), cipher::binary>>, key) do
    case :crypto.crypto_one_time_aead(:aes_256_gcm, key, iv, cipher, @aad, tag, false) do
      :error -> nil
      plain -> {:ok, plain}
    end
  end

  defp decrypt_with(_value, _key), do: nil

  defp key, do: derive(Application.fetch_env!(:ruta_radar, :encryption_key))

  defp legacy_keys do
    :ruta_radar
    |> Application.get_env(:legacy_encryption_keys, [])
    |> Enum.map(&derive/1)
  end

  defp derive(<<_::binary-size(32)>> = key), do: key
  defp derive(secret), do: :crypto.hash(:sha256, secret)
end
