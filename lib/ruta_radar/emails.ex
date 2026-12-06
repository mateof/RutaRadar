defmodule RutaRadar.Emails do
  import Swoosh.Email

  alias RutaRadar.{Mailer, Settings}
  alias RutaRadar.Accounts.User

  import RutaRadar.Format, only: [escape_html: 1]

  require Logger

  def configured? do
    case Application.get_env(:ruta_radar, :mail_enabled) do
      nil -> Settings.smtp_configured?()
      value -> value
    end
  end

  def notice(%User{email: to} = user, title, lines, url) when is_binary(to) do
    if configured?() do
      new()
      |> to({User.label(user), to})
      |> from(sender())
      |> subject(title)
      |> text_body(Enum.join(lines, "\n") <> if(url, do: "\n\n" <> url, else: ""))
      |> html_body(html(title, lines, url))
      |> Mailer.deliver(Settings.mailer_options())
      |> tap(fn
        {:ok, _} -> :ok
        {:error, reason} -> Logger.warning("Email failed: #{inspect(reason)}")
      end)
    else
      :skipped
    end
  end

  def notice(_user, _title, _lines, _url), do: :skipped

  defp sender do
    smtp = Settings.smtp()
    {smtp.from_name || "RutaRadar", smtp.from}
  end

  def html(title, lines, url) do
    paragraphs = Enum.map_join(lines, "", &"<p style=\"margin:0 0 10px\">#{escape_html(&1)}</p>")

    button =
      if url,
        do:
          "<p style=\"margin:18px 0 0\"><a href=\"#{escape_html(url)}\" style=\"display:inline-block;background:#1d4ed8;color:#fff;padding:10px 16px;border-radius:6px;text-decoration:none;font-weight:600\">Abrir en RutaRadar</a></p>",
        else: ""

    """
    <!doctype html>
    <html lang="es"><body style="margin:0;background:#eef2f7;font-family:system-ui,-apple-system,Segoe UI,sans-serif;color:#0f172a">
    <div style="max-width:560px;margin:24px auto;background:#fff;border-radius:10px;overflow:hidden;border:1px solid #d7dee8">
    <div style="background:#16305c;color:#fff;padding:14px 20px;font-weight:700;letter-spacing:.01em">RutaRadar</div>
    <div style="padding:20px">
    <h1 style="font-size:19px;margin:0 0 14px">#{escape_html(title)}</h1>
    #{paragraphs}#{button}
    </div></div></body></html>
    """
  end
end
