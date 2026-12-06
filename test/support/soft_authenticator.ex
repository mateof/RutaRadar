defmodule RutaRadar.SoftAuthenticator do
  defstruct [:credential_id, :public, :private, :rp_id, :origin, sign_count: 0]

  def new(origin) do
    {public, private} = :crypto.generate_key(:ecdh, :prime256v1)

    %__MODULE__{
      credential_id: :crypto.strong_rand_bytes(32),
      public: public,
      private: private,
      rp_id: URI.parse(origin).host,
      origin: origin
    }
  end

  def b64(bin), do: Base.url_encode64(bin, padding: false)

  def attestation(%__MODULE__{} = authenticator, challenge_bytes, opts \\ []) do
    <<4, x::binary-size(32), y::binary-size(32)>> = authenticator.public

    cose_key =
      CBOR.encode(%{
        1 => 2,
        3 => -7,
        -1 => 1,
        -2 => %CBOR.Tag{tag: :bytes, value: x},
        -3 => %CBOR.Tag{tag: :bytes, value: y}
      })

    auth_data =
      :crypto.hash(:sha256, authenticator.rp_id) <>
        <<0x45, authenticator.sign_count::32>> <>
        <<0::128>> <>
        <<byte_size(authenticator.credential_id)::16>> <>
        authenticator.credential_id <> cose_key

    attestation_object =
      CBOR.encode(%{
        "fmt" => "none",
        "attStmt" => %{},
        "authData" => %CBOR.Tag{tag: :bytes, value: auth_data}
      })

    client_data =
      client_data("webauthn.create", challenge_bytes, opts[:origin] || authenticator.origin)

    %{"attestationObject" => b64(attestation_object), "clientDataJSON" => b64(client_data)}
  end

  def assertion(%__MODULE__{} = authenticator, challenge_bytes, opts \\ []) do
    sign_count = Keyword.get(opts, :sign_count, authenticator.sign_count + 1)
    auth_data = :crypto.hash(:sha256, authenticator.rp_id) <> <<0x05, sign_count::32>>

    client_data =
      client_data("webauthn.get", challenge_bytes, opts[:origin] || authenticator.origin)

    signature =
      :crypto.sign(
        :ecdsa,
        :sha256,
        auth_data <> :crypto.hash(:sha256, client_data),
        [authenticator.private, :prime256v1]
      )

    %{
      "rawId" => b64(authenticator.credential_id),
      "authenticatorData" => b64(auth_data),
      "signature" => b64(signature),
      "clientDataJSON" => b64(client_data)
    }
  end

  defp client_data(type, challenge_bytes, origin) do
    Jason.encode!(%{
      type: type,
      challenge: b64(challenge_bytes),
      origin: origin,
      crossOrigin: false
    })
  end
end
