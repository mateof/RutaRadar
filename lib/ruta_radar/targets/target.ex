defmodule RutaRadar.Targets.Target do
  use Ecto.Schema

  import Ecto.Changeset

  schema "targets" do
    belongs_to :user, RutaRadar.Accounts.User
    field :name, :string
    field :host, :string
    field :port, :integer, default: 443
    field :path, :string, default: "/"
    field :mode, :string, default: "https"
    field :fixed_routes, :boolean, default: true
    field :enabled, :boolean, default: true
    field :notify, :boolean, default: true
    field :public, :boolean, default: false
    field :last_status, :string
    field :last_reason, :string
    field :last_checked_at, :utc_datetime
    field :status_since, :utc_datetime
    field :cert_expires_at, :utc_datetime
    field :cert_warned_at, :utc_datetime
    field :chain_head, :string

    timestamps(type: :utc_datetime)
  end

  @fields ~w(name host port path mode fixed_routes enabled notify public)a

  def changeset(target, attrs) do
    target
    |> cast(attrs, @fields)
    |> update_change(:host, &normalize_host/1)
    |> update_change(:name, &String.trim/1)
    |> update_change(:path, &normalize_path/1)
    |> validate_required([:name, :host, :port, :mode])
    |> validate_length(:name, max: 60)
    |> validate_inclusion(:mode, ["https", "tcp"])
    |> validate_number(:port, greater_than: 0, less_than: 65_536)
    |> validate_format(
      :host,
      ~r/^(?=.{1,253}$)([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$|^\d{1,3}(\.\d{1,3}){3}$/,
      message: "escribe un nombre como servicio.ejemplo.com"
    )
    |> validate_format(:path, ~r{^/[^\s]*$}, message: "debe empezar por /")
  end

  def normalize_host(nil), do: nil

  def normalize_host(value) do
    value
    |> String.trim()
    |> String.downcase()
    |> String.replace(~r{^[a-z]+://}, "")
    |> String.split(["/", "?", "#"], parts: 2)
    |> hd()
    |> String.replace(~r/:\d+$/, "")
  end

  defp normalize_path(nil), do: "/"

  defp normalize_path(value) do
    case String.trim(value) do
      "" -> "/"
      "/" <> _ = path -> path
      path -> "/" <> path
    end
  end

  def url(%__MODULE__{mode: "tcp", host: host, port: port}), do: "#{host}:#{port}"
  def url(%__MODULE__{host: host, port: 443, path: path}), do: "https://#{host}#{path}"
  def url(%__MODULE__{host: host, port: port, path: path}), do: "https://#{host}:#{port}#{path}"
end
