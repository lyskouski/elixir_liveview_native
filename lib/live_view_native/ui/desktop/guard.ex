defmodule LiveViewNative.UI.Desktop.Guard do
  @moduledoc """
  The plug in front of the app's endpoint on desktop (`docs/adr/R-038.md`,
  D3).

  `LiveViewNative.UI.Desktop` serves this plug on its loopback listener.
  It checks every request before any app code runs, and calls the endpoint
  (`endpoint.call/2`) only for requests from the app's own window. Phoenix
  dispatches the `/live/websocket` upgrade inside `endpoint.call/2`, so one
  check covers pages, static files and the LiveView socket.

  The rules, in order:

    1. **Ready.** Until the runtime has stored its port and token, every
       request is refused.
    2. **Host.** The `Host` header must be exactly `127.0.0.1:<port>` or
       `localhost:<port>`. This stops DNS rebinding: a page whose name
       resolves to loopback still sends its own name as `Host`.
    3. **Token in the query.** A `GET` or `HEAD` whose `lvn_desktop_token`
       query parameter equals the token gets the session cookie
       `_lvn_desktop_token_<port>` (`HttpOnly`, `SameSite=Strict`,
       `Path=/`, no `Expires` or `Max-Age`) and a `302` to the same path
       without the parameter, so the token never stays in a URL the page
       can read. Any other request with that parameter is refused.
    4. **Cookie.** A request with the right cookie passes to the endpoint.
       The cookie is removed from the request first, so app code, the
       endpoint's logger and crash reports never see it. Other cookies are
       kept, and `conn.host` is set to `"localhost"`, so `Plug.SSL`
       (`force_ssl`) with its default exclusion does not redirect the window
       to `https`. Its response's Content-Security-Policy, if any, allows
       `'unsafe-eval'` for the window's own scripts
       (`LiveViewNative.UI.Desktop.WebViewCSP`).
    5. Everything else is refused.

  A refused request gets `403` with the `text/plain` body `Forbidden`, the
  same for every reason, and the conn is halted. One `:warning` line is
  logged with the method and path only; never the query string, a header,
  the cookie or the token.

  Values are compared with `Plug.Crypto.secure_compare/2`.
  """

  @behaviour Plug

  require Logger

  import Plug.Conn

  alias LiveViewNative.UI.Desktop
  alias LiveViewNative.UI.Desktop.WebViewCSP

  @cookie_prefix "_lvn_desktop_token_"

  @typedoc "The options: the runtime's protected ETS table and the endpoint."
  @type options :: %{table: :ets.tid(), endpoint: module()}

  @doc """
  The name of the session cookie for a runtime on `port`. The port is part
  of the name because cookies are not separated by port.
  """
  @spec cookie_name(:inet.port_number()) :: String.t()
  def cookie_name(port), do: @cookie_prefix <> Integer.to_string(port)

  @impl Plug
  @doc "Returns the options unchanged."
  @spec init(options()) :: options()
  def init(%{table: _, endpoint: _} = opts), do: opts

  @impl Plug
  @doc "Checks the request, then answers it or passes it to the endpoint."
  @spec call(Plug.Conn.t(), options()) :: Plug.Conn.t()
  def call(conn, %{table: table, endpoint: endpoint}) do
    case lookup(table) do
      {port, token} -> check(conn, port, token, endpoint)
      nil -> refuse(conn, nil)
    end
  end

  defp lookup(table) do
    case :ets.lookup(table, :guard) do
      [{:guard, port, token}] -> {port, token}
      _ -> nil
    end
  rescue
    ArgumentError -> nil
  end

  defp check(conn, port, token, endpoint) do
    with true <- host_ok?(conn, port),
         {:ok, query} <- decode_query(conn.query_string) do
      param = Desktop.token_param()

      cond do
        Map.has_key?(query, param) ->
          exchange(conn, port, token, Map.pop(query, param))

        cookie_ok?(conn, port, token) ->
          # The Host header is 127.0.0.1:<port> or localhost:<port>, the same
          # loopback origin. "localhost" is what Plug.SSL exempts by default,
          # so an app built with force_ssl is not redirected to https
          # (docs/adr/R-042.md, D6).
          %{conn | host: "localhost"}
          |> drop_cookie(cookie_name(port))
          |> register_before_send(&WebViewCSP.allow_eval/1)
          |> endpoint.call(endpoint.init([]))

        true ->
          refuse(conn, token)
      end
    else
      _ -> refuse(conn, token)
    end
  end

  defp host_ok?(conn, port) do
    case get_req_header(conn, "host") do
      [host] -> host in ["127.0.0.1:#{port}", "localhost:#{port}"]
      _ -> false
    end
  end

  defp decode_query(query_string) do
    {:ok, Plug.Conn.Query.decode(query_string)}
  rescue
    _ -> :error
  end

  defp exchange(%{method: method} = conn, port, token, {value, rest})
       when method in ["GET", "HEAD"] and is_binary(value) do
    if Plug.Crypto.secure_compare(value, token) do
      location =
        case Plug.Conn.Query.encode(rest) do
          "" -> safe_path(conn.request_path)
          query -> safe_path(conn.request_path) <> "?" <> query
        end

      conn
      |> put_resp_header(
        "set-cookie",
        "#{cookie_name(port)}=#{token}; Path=/; HttpOnly; SameSite=Strict"
      )
      |> put_resp_header("location", location)
      |> put_resp_header("cache-control", "no-store")
      |> put_resp_header("referrer-policy", "no-referrer")
      |> send_resp(302, "")
      |> halt()
    else
      refuse(conn, token)
    end
  end

  defp exchange(conn, _port, token, _), do: refuse(conn, token)

  # "//host/path" would be a protocol-relative redirect to another host, and
  # browsers read "/\host/path" the same way, so leading slashes and
  # backslashes are all dropped.
  defp safe_path(path), do: "/" <> String.replace(path, ~r/\A[\/\\]+/, "")

  defp cookie_ok?(conn, port, token) do
    name = cookie_name(port)

    conn
    |> cookie_pairs()
    |> Enum.any?(fn
      {^name, value} -> Plug.Crypto.secure_compare(value, token)
      _ -> false
    end)
  end

  defp cookie_pairs(conn) do
    for pair <- raw_cookies(conn) do
      case String.split(pair, "=", parts: 2) do
        [name, value] -> {String.trim(name), String.trim(value)}
        [name] -> {String.trim(name), ""}
      end
    end
  end

  defp raw_cookies(conn) do
    conn
    |> get_req_header("cookie")
    |> Enum.flat_map(&String.split(&1, ";"))
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  defp drop_cookie(conn, name) do
    kept =
      Enum.reject(raw_cookies(conn), fn pair ->
        [cookie | _] = String.split(pair, "=", parts: 2)
        String.trim(cookie) == name
      end)

    conn = delete_req_header(conn, "cookie")

    case kept do
      [] -> conn
      pairs -> put_req_header(conn, "cookie", Enum.join(pairs, "; "))
    end
  end

  defp refuse(conn, token) do
    Logger.warning(
      "LiveViewNative.UI.Desktop refused #{conn.method} #{log_path(conn.request_path, token)}"
    )

    conn
    |> put_resp_content_type("text/plain")
    |> send_resp(403, "Forbidden")
    |> halt()
  end

  # A path can hold the token only when someone who has it put it there;
  # it is still kept out of the log.
  defp log_path(path, token) when is_binary(token) and token != "",
    do: String.replace(path, token, "**redacted**")

  defp log_path(path, _), do: path
end
