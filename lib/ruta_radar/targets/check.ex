defmodule RutaRadar.Targets.Check do
  use Ecto.Schema

  schema "checks" do
    belongs_to :target, RutaRadar.Targets.Target
    field :at, :utc_datetime_usec
    field :status, :string
    field :data, :string
    field :prev_hash, :string
    field :hash, :string
  end

  def decoded(%__MODULE__{data: data}), do: Jason.decode!(data)
end
