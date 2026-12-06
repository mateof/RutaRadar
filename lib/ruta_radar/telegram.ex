defmodule RutaRadar.Telegram do
  require Logger

  def token, do: RutaRadar.Settings.telegram_token()

  def enabled?, do: is_binary(token()) and token() != ""

  def send_message(chat_id, text, opts \\ []) do
    payload =
      %{
        chat_id: chat_id,
        text: text,
        parse_mode: "HTML",
        link_preview_options: %{is_disabled: true}
      }
      |> maybe_put(:reply_markup, keyboard(opts[:buttons]))

    request("sendMessage", payload)
  end

  def send_document(chat_id, filename, content, caption) do
    token = Application.get_env(:ruta_radar, :telegram_http, true) && token()

    if is_binary(token) and token != "" do
      case Req.post("https://api.telegram.org/bot#{token}/sendDocument",
             form_multipart: [
               chat_id: to_string(chat_id),
               caption: caption,
               parse_mode: "HTML",
               document: {content, filename: filename, content_type: "application/zip"}
             ],
             retry: false,
             receive_timeout: 60_000
           ) do
        {:ok, %{status: 200, body: %{"ok" => true, "result" => result}}} -> {:ok, result}
        {:ok, %{body: body}} -> {:error, body}
        {:error, reason} -> {:error, reason}
      end
    else
      {:error, :disabled}
    end
  end

  def answer_callback(callback_id, text \\ nil) do
    request("answerCallbackQuery", maybe_put(%{callback_query_id: callback_id}, :text, text))
  end

  def get_updates(offset, timeout \\ 30) do
    request(
      "getUpdates",
      %{offset: offset, timeout: timeout, allowed_updates: ["message", "callback_query"]},
      receive_timeout: (timeout + 10) * 1000
    )
  end

  def set_commands(commands), do: request("setMyCommands", %{commands: commands})

  def bot_username do
    key = {__MODULE__, :username, :erlang.phash2(token())}

    case :persistent_term.get(key, nil) do
      nil ->
        case get_me() do
          {:ok, %{"username" => name}} ->
            :persistent_term.put(key, name)
            name

          _ ->
            nil
        end

      name ->
        name
    end
  end

  def get_me(token \\ nil), do: request("getMe", %{}, token: token)

  def deep_link(code) do
    case bot_username() do
      nil -> nil
      name -> "https://t.me/#{name}?start=#{code}"
    end
  end

  def escape(nil), do: ""

  def escape(text) do
    text
    |> to_string()
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
  end

  defp request(method, payload, opts \\ []) do
    token = Application.get_env(:ruta_radar, :telegram_http, true) && (opts[:token] || token())

    if is_binary(token) and token != "" do
      url = "https://api.telegram.org/bot#{token}/#{method}"

      case Req.post(url,
             json: payload,
             retry: false,
             receive_timeout: opts[:receive_timeout] || 15_000
           ) do
        {:ok, %{status: 200, body: %{"ok" => true, "result" => result}}} ->
          {:ok, result}

        {:ok, %{body: body}} ->
          Logger.warning("Telegram #{method} failed: #{inspect(body)}")
          {:error, body}

        {:error, reason} ->
          {:error, reason}
      end
    else
      {:error, :disabled}
    end
  end

  defp keyboard(nil), do: nil
  defp keyboard([]), do: nil
  defp keyboard(rows), do: %{inline_keyboard: rows}

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)
end
