defmodule RutaRadar.Local do
  def now, do: NaiveDateTime.local_now()

  def offset do
    round(NaiveDateTime.diff(NaiveDateTime.local_now(), NaiveDateTime.utc_now()) / 900) * 900
  end

  def from_utc(nil), do: nil
  def from_utc(%DateTime{} = dt), do: dt |> DateTime.to_naive() |> NaiveDateTime.add(offset())

  def to_utc(nil), do: nil

  def to_utc(%NaiveDateTime{} = naive) do
    naive |> NaiveDateTime.add(-offset()) |> DateTime.from_naive!("Etc/UTC")
  end
end
