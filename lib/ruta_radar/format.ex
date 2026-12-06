defmodule RutaRadar.Format do
  alias RutaRadar.Local

  def date(nil), do: nil

  def date(ms) when is_integer(ms) do
    ms
    |> DateTime.from_unix!(:millisecond)
    |> Local.from_utc()
    |> Calendar.strftime("%d/%m/%Y")
  end

  def date(_), do: nil

  def datetime(nil), do: "nunca"

  def datetime(%DateTime{} = dt),
    do: dt |> Local.from_utc() |> Calendar.strftime("%d/%m/%Y %H:%M")

  def datetime_seconds(nil), do: "—"

  def datetime_seconds(%DateTime{} = dt),
    do: dt |> Local.from_utc() |> Calendar.strftime("%d/%m/%Y %H:%M:%S")

  def time(nil), do: "—"
  def time(%DateTime{} = dt), do: dt |> Local.from_utc() |> Calendar.strftime("%H:%M")

  def duration(seconds) when is_integer(seconds) and seconds < 60, do: "#{max(seconds, 0)} s"
  def duration(seconds) when is_integer(seconds) and seconds < 3600, do: "#{div(seconds, 60)} min"

  def duration(seconds) when is_integer(seconds) and seconds < 86_400 do
    case rem(div(seconds, 60), 60) do
      0 -> "#{div(seconds, 3600)} h"
      m -> "#{div(seconds, 3600)} h #{m} min"
    end
  end

  def duration(seconds) when is_integer(seconds) do
    case rem(div(seconds, 3600), 24) do
      0 -> "#{div(seconds, 86_400)} d"
      h -> "#{div(seconds, 86_400)} d #{h} h"
    end
  end

  def bytes(nil), do: "—"
  def bytes(n) when n < 1024, do: "#{n} B"
  def bytes(n) when n < 1_048_576, do: "#{Float.round(n / 1024, 1)} KB"
  def bytes(n), do: "#{Float.round(n / 1_048_576, 1)} MB"

  def relative(nil), do: "nunca"

  def relative(%DateTime{} = dt) do
    seconds = DateTime.diff(DateTime.utc_now(), dt)

    cond do
      seconds < -86_400 -> "en #{div(-seconds, 86_400)} d"
      seconds < -3600 -> "en #{div(-seconds, 3600)} h"
      seconds < -60 -> "en #{div(-seconds, 60)} min"
      seconds < 0 -> "en unos segundos"
      seconds < 60 -> "hace unos segundos"
      seconds < 3600 -> "hace #{div(seconds, 60)} min"
      seconds < 86_400 -> "hace #{div(seconds, 3600)} h"
      true -> "hace #{div(seconds, 86_400)} d"
    end
  end

  def interval(minutes) when rem(minutes, 1440) == 0,
    do: plural(div(minutes, 1440), "día", "días")

  def interval(minutes) when rem(minutes, 60) == 0, do: "#{div(minutes, 60)} h"
  def interval(minutes), do: "#{minutes} min"

  defp plural(1, one, _), do: "1 #{one}"
  defp plural(n, _, many), do: "#{n} #{many}"

  def escape_html(nil), do: ""

  def escape_html(text) do
    text
    |> to_string()
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
  end
end
