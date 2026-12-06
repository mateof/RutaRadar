defmodule RutaRadar.Auth.Passkeys do
  import Ecto.Query

  alias RutaRadar.{Repo, Settings}
  alias RutaRadar.Accounts.User
  alias RutaRadar.Auth.Passkey

  def list(%User{id: user_id}),
    do: Repo.all(from p in Passkey, where: p.user_id == ^user_id, order_by: [asc: p.inserted_at])

  def any?, do: Repo.exists?(Passkey)

  def user_handle(%User{id: id}), do: "rutaradar-user-#{id}"

  def relying_party do
    case Settings.public_url() && URI.parse(Settings.public_url()) do
      %URI{scheme: scheme, host: host, port: port}
      when scheme in ["http", "https"] and is_binary(host) ->
        cond do
          match?({:ok, _}, :inet.parse_address(String.to_charlist(host))) ->
            {:error, :ip_address}

          scheme == "https" or host == "localhost" ->
            {:ok, %{origin: origin(scheme, host, port), rp_id: host}}

          true ->
            {:error, :insecure}
        end

      _ ->
        {:error, :no_public_url}
    end
  end

  defp origin(scheme, host, port) when port in [nil, 80, 443], do: "#{scheme}://#{host}"
  defp origin(scheme, host, port), do: "#{scheme}://#{host}:#{port}"

  def registration_challenge do
    with {:ok, rp} <- relying_party() do
      {:ok,
       Wax.new_registration_challenge(
         origin: rp.origin,
         rp_id: rp.rp_id,
         attestation: "none",
         user_verification: "preferred"
       )}
    end
  end

  def authentication_challenge(opts \\ []) do
    with {:ok, rp} <- relying_party() do
      {:ok,
       Wax.new_authentication_challenge(
         [
           origin: rp.origin,
           rp_id: rp.rp_id,
           user_verification: "preferred",
           allow_credentials: []
         ] ++ opts
       )}
    end
  end

  def register(%User{} = user, name, attestation_object, client_data_json, challenge) do
    with {:ok, {auth_data, _attestation}} <-
           Wax.register(attestation_object, client_data_json, challenge) do
      credential = auth_data.attested_credential_data

      %Passkey{}
      |> Passkey.changeset(%{
        user_id: user.id,
        name: name,
        credential_id: credential.credential_id,
        cose_key: :erlang.term_to_binary(credential.credential_public_key),
        sign_count: auth_data.sign_count,
        aaguid: credential.aaguid
      })
      |> Repo.insert()
    end
  end

  def authenticate(credential_id, authenticator_data, signature, client_data_json, challenge) do
    with %Passkey{} = passkey <- Repo.get_by(Passkey, credential_id: credential_id),
         {:ok, auth_data} <-
           Wax.authenticate(
             credential_id,
             authenticator_data,
             signature,
             client_data_json,
             challenge,
             [{passkey.credential_id, cose_key(passkey)}]
           ),
         true <- sign_count_ok?(passkey.sign_count, auth_data.sign_count) || {:error, :cloned} do
      passkey
      |> Ecto.Changeset.change(
        sign_count: auth_data.sign_count,
        last_used_at: DateTime.utc_now() |> DateTime.truncate(:second)
      )
      |> Repo.update()
    else
      nil -> {:error, :unknown_credential}
      error -> error
    end
  end

  def sign_count_ok?(_stored, 0), do: true
  def sign_count_ok?(stored, new), do: new > stored

  def delete(%User{id: user_id}, id) do
    case Repo.get_by(Passkey, id: id, user_id: user_id) do
      nil -> {:error, :not_found}
      passkey -> Repo.delete(passkey)
    end
  end

  def manager(%Passkey{aaguid: aaguid}) when is_binary(aaguid) and byte_size(aaguid) == 16 do
    Map.get(
      %{
        "d548826e79b4db40a3d811116f7e8349" => "Bitwarden",
        "fbfc3007154e4ecc8c0b6e020557d7bd" => "iCloud",
        "ea9b8d664d011d213ce4b6b48cb575d4" => "Google",
        "bada5566a7aa401fbd96453f2d47d8b1" => "1Password",
        "08987058cadc4b81b6e130de50dcbe96" => "Windows Hello",
        "9ddd1817af5a4672a2b93e3dd95000a9" => "Windows Hello",
        "531126d6e717415c93203d9b79ffa9a0" => "Proton Pass"
      },
      Base.encode16(aaguid, case: :lower)
    )
  end

  def manager(_), do: nil

  defp cose_key(%Passkey{cose_key: bin}), do: :erlang.binary_to_term(bin, [:safe])
end
