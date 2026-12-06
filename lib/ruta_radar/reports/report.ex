defmodule RutaRadar.Reports.Report do
  use Ecto.Schema

  schema "reports" do
    belongs_to :user, RutaRadar.Accounts.User
    field :title, :string
    field :from, :utc_datetime
    field :to, :utc_datetime
    field :target_ids, :string
    field :file, :string
    field :sha256, :string
    field :size, :integer
    field :tsa_time, :string
    field :tsa_status, :string
    field :checks_count, :integer
    field :incidents_count, :integer

    timestamps(type: :utc_datetime)
  end

  def target_ids(%__MODULE__{target_ids: json}), do: Jason.decode!(json)
end
