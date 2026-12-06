defmodule RutaRadar.Targets.Incident do
  use Ecto.Schema

  schema "incidents" do
    belongs_to :target, RutaRadar.Targets.Target
    field :kind, :string
    field :started_at, :utc_datetime
    field :ended_at, :utc_datetime
    field :checks_count, :integer, default: 1
    field :details, :string

    timestamps(type: :utc_datetime)
  end

  def details(%__MODULE__{details: nil}), do: %{}
  def details(%__MODULE__{details: json}), do: Jason.decode!(json)

  def duration_seconds(%__MODULE__{started_at: started, ended_at: ended}),
    do: DateTime.diff(ended || DateTime.utc_now(), started)

  def ongoing?(%__MODULE__{ended_at: nil}), do: true
  def ongoing?(_), do: false

  def confirmed?(%__MODULE__{checks_count: count}), do: count >= 2
end
