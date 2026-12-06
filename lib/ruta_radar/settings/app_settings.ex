defmodule RutaRadar.Settings.AppSettings do
  use Ecto.Schema

  import Ecto.Changeset

  alias RutaRadar.Encrypted

  schema "app_settings" do
    field :public_url, :string
    field :telegram_token, Encrypted
    field :smtp_host, :string
    field :smtp_port, :integer
    field :smtp_security, :string
    field :smtp_username, :string
    field :smtp_password, Encrypted
    field :smtp_from, :string
    field :smtp_from_name, :string
    field :interval_seconds, :integer
    field :fixed_routes, :string
    field :hayahora_enabled, :boolean
    field :isp, :string
    field :tsa_url, :string
    field :retention_days, :integer

    timestamps(type: :utc_datetime)
  end

  @fields ~w(public_url telegram_token smtp_host smtp_port smtp_security smtp_username
             smtp_password smtp_from smtp_from_name interval_seconds fixed_routes
             hayahora_enabled isp tsa_url retention_days)a

  def changeset(settings, attrs) do
    settings
    |> cast(attrs, @fields)
    |> update_change(:public_url, &blank_to_nil/1)
    |> update_change(:telegram_token, &blank_to_nil/1)
    |> update_change(:smtp_host, &blank_to_nil/1)
    |> update_change(:smtp_username, &blank_to_nil/1)
    |> update_change(:smtp_password, &blank_to_nil/1)
    |> update_change(:smtp_from, &blank_to_nil/1)
    |> update_change(:smtp_from_name, &blank_to_nil/1)
    |> validate_inclusion(:smtp_security, ["starttls", "ssl", "none"])
    |> validate_number(:smtp_port, greater_than: 0, less_than: 65_536)
    |> validate_format(:public_url, ~r{^https?://[^\s/]+},
      message: "debe empezar por http:// o https://"
    )
    |> validate_format(:telegram_token, ~r/^\d+:[A-Za-z0-9_-]{30,}$/,
      message: "no parece un token de @BotFather"
    )
    |> validate_format(:smtp_from, ~r/^[^\s@]+@[^\s@]+\.[^\s@]+$/,
      message: "no es un correo válido"
    )
    |> update_change(:public_url, &(&1 && String.trim_trailing(&1, "/")))
    |> update_change(:tsa_url, &blank_to_nil/1)
    |> update_change(:fixed_routes, &normalize_routes/1)
    |> validate_number(:interval_seconds,
      greater_than_or_equal_to: 60,
      less_than_or_equal_to: 3600
    )
    |> validate_number(:retention_days, greater_than_or_equal_to: 7, less_than_or_equal_to: 3650)
    |> validate_inclusion(:isp, RutaRadar.Hayahora.isps())
    |> validate_format(:tsa_url, ~r{^https?://[^\s/]+},
      message: "debe empezar por http:// o https://"
    )
    |> validate_change(:fixed_routes, fn :fixed_routes, value ->
      bad = value |> RutaRadar.Routes.parse() |> Enum.filter(&match?({:error, _}, &1))

      case bad do
        [] -> []
        [{:error, item} | _] -> [fixed_routes: "#{item} no es una IP válida"]
      end
    end)
  end

  defp normalize_routes(nil), do: nil

  defp normalize_routes(value) do
    value
    |> String.split(["\n", ",", ";"], trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.join("\n")
    |> blank_to_nil()
  end

  defp blank_to_nil(nil), do: nil

  defp blank_to_nil(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end
end
