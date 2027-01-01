defmodule LiveViewNative.UI.DesktopTest do
  # R-038 (docs/adr/R-038.md): the desktop runtime and its guard, over real
  # sockets on the loopback interface. Not async: it writes the application
  # env and opens ports.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias LiveViewNative.UI.Desktop
  alias LiveViewNative.UI.Desktop.Guard
  alias LiveViewNativeTest.DesktopEndpoint

  @moduletag :capture_log

  @base_config [
    secret_key_base: String.duplicate("desktop-secret-", 5),
    live_view: [signing_salt: "desktopLiveSalt1"],
    render_errors: [formats: [html: LiveViewNativeTest.DesktopErrorHTML], layout: false],
    http: [ip: {127, 0, 0, 1}, port: 4999],
    url: [host: "example.com", port: 443, scheme: "https", path: "/"]
  ]

  @ws_key "dGhlIHNhbXBsZSBub25jZQ=="

  setup do
    previous = Application.fetch_env(:live_view_native, DesktopEndpoint)
    Application.put_env(:live_view_native, DesktopEndpoint, @base_config)
    Application.put_env(:live_view_native, :desktop_test_pid, self())

    on_exit(fn ->
      Application.delete_env(:live_view_native, :desktop_test_pid)

      case previous do
        {:ok, value} -> Application.put_env(:live_view_native, DesktopEndpoint, value)
        :error -> Application.delete_env(:live_view_native, DesktopEndpoint)
      end
    end)

    {:ok, name: :"lvn_desktop_test_#{System.unique_integer([:positive])}"}
  end

  # Starts the runtime, then the endpoint, as an app does.
  defp start_runtime(name, opts \\ []) do
    {:ok, desktop} =
      Desktop.start(opts ++ [endpoint: DesktopEndpoint, start: "/desk", name: name])

    on_exit(fn -> Desktop.stop(name) end)
    desktop
  end

  defp start_all(name, opts \\ []) do
    desktop = start_runtime(name, opts)
    start_supervised!(DesktopEndpoint)
    desktop
  end

  defp cookie(%Desktop{port: port, token: token}), do: "#{Guard.cookie_name(port)}=#{token}"

  # -- HTTP over :gen_tcp ----------------------------------------------------------
  #
  # :httpc is not used: in the OTP install this suite was written on, :inets
  # lacks :http_util and every :httpc request fails. A small HTTP/1.1 client
  # over :gen_tcp sends exactly the headers a test gives, with the usual
  # Host header, and reads the whole response.

  defp get(url, headers \\ []) do
    %URI{host: "127.0.0.1", port: port, path: path, query: query} = URI.parse(url)
    target = if query, do: "#{path}?#{query}", else: path

    {:ok, socket} = :gen_tcp.connect({127, 0, 0, 1}, port, [:binary, active: false], 2_000)

    request =
      "GET #{target} HTTP/1.1\r\n" <>
        "host: 127.0.0.1:#{port}\r\nconnection: close\r\n" <>
        Enum.map_join(headers, "", fn {k, v} -> "#{k}: #{v}\r\n" end) <> "\r\n"

    :ok = :gen_tcp.send(socket, request)
    response = recv_all(socket, "")
    :gen_tcp.close(socket)

    [head, body] = String.split(response, "\r\n\r\n", parts: 2)
    [status_line | lines] = String.split(head, "\r\n")
    ["HTTP/1.1", code | _] = String.split(status_line, " ")

    resp_headers =
      for line <- lines do
        [k, v] = String.split(line, ":", parts: 2)
        {String.downcase(k), String.trim(v)}
      end

    body =
      if header(resp_headers, "transfer-encoding") == ["chunked"],
        do: dechunk(body, ""),
        else: body

    {String.to_integer(code), resp_headers, body}
  end

  defp recv_all(socket, acc) do
    case :gen_tcp.recv(socket, 0, 5_000) do
      {:ok, data} -> recv_all(socket, acc <> data)
      {:error, _} -> acc
    end
  end

  defp dechunk(data, acc) do
    [size, rest] = String.split(data, "\r\n", parts: 2)

    case String.to_integer(size, 16) do
      0 ->
        acc

      n ->
        <<chunk::binary-size(n), "\r\n", rest::binary>> = rest
        dechunk(rest, acc <> chunk)
    end
  end

  defp path_url(%Desktop{port: port}, path), do: "http://127.0.0.1:#{port}#{path}"

  defp header(headers, name) do
    for {^name, value} <- headers, do: value
  end

  # -- raw requests over :gen_tcp ----------------------------------------------

  defp raw(port, method, path, headers) do
    {:ok, socket} = :gen_tcp.connect({127, 0, 0, 1}, port, [:binary, active: false], 2_000)

    request =
      "#{method} #{path} HTTP/1.1\r\n" <>
        Enum.map_join(headers, "", fn {k, v} -> "#{k}: #{v}\r\n" end) <> "\r\n"

    :ok = :gen_tcp.send(socket, request)
    head = recv_head(socket, "")
    :gen_tcp.close(socket)

    ["HTTP/1.1", code | _] = head |> String.split("\r\n") |> hd() |> String.split(" ")
    {String.to_integer(code), head}
  end

  defp recv_head(socket, acc) do
    if String.contains?(acc, "\r\n\r\n") do
      acc
    else
      case :gen_tcp.recv(socket, 0, 5_000) do
        {:ok, data} -> recv_head(socket, acc <> data)
        {:error, _} -> acc
      end
    end
  end

  defp upgrade(%Desktop{port: port}, extra) do
    raw(
      port,
      "GET",
      "/live/websocket?vsn=2.0.0",
      [
        {"Host", "127.0.0.1:#{port}"},
        {"Connection", "Upgrade"},
        {"Upgrade", "websocket"},
        {"Sec-WebSocket-Version", "13"},
        {"Sec-WebSocket-Key", @ws_key}
      ] ++ extra
    )
  end

  defp contains_token?(value, token) when is_binary(value), do: String.contains?(value, token)

  defp contains_token?(value, token) when is_list(value),
    do: Enum.any?(value, &contains_token?(&1, token))

  defp contains_token?(value, token) when is_tuple(value),
    do: value |> Tuple.to_list() |> contains_token?(token)

  defp contains_token?(%_{} = value, token),
    do: value |> Map.from_struct() |> contains_token?(token)

  defp contains_token?(value, token) when is_map(value),
    do: Enum.any?(value, fn {k, v} -> contains_token?(k, token) or contains_token?(v, token) end)

  defp contains_token?(_, _), do: false

  # -- tests --------------------------------------------------------------------

  test "listens on 127.0.0.1 on a port picked by the system", %{name: name} do
    desktop = start_runtime(name)

    assert desktop.port > 0
    assert desktop.port != 4999
    assert :ranch.get_addr({Desktop, name}) == {{127, 0, 0, 1}, desktop.port}
    assert desktop.endpoint == DesktopEndpoint

    assert desktop.url ==
             "http://127.0.0.1:#{desktop.port}/desk?lvn_desktop_token=#{desktop.token}"

    assert Desktop.info(name) == desktop
  end

  test "each launch gets a new 32-byte token", %{name: name} do
    first = start_runtime(name)
    :ok = Desktop.stop(first)
    second = start_runtime(name)

    assert first.token != second.token
    assert first.url != second.url
    assert {:ok, bytes} = Base.url_decode64(first.token, padding: false)
    assert byte_size(bytes) == 32
    assert {:ok, bytes} = Base.url_decode64(second.token, padding: false)
    assert byte_size(bytes) == 32
  end

  test "a request without a token is refused before app code runs", %{name: name} do
    desktop = start_all(name)

    {status, headers, body} = get(path_url(desktop, "/desk"))

    assert status == 403
    assert body == "Forbidden"
    assert [content_type] = header(headers, "content-type")
    assert content_type =~ "text/plain"
    refute_received {:desktop_live_mounted, _}
    refute_received {:desktop_request_cookies, _}
  end

  test "wrong tokens and tokens in the wrong place are refused", %{name: name} do
    previous = start_runtime(name)
    :ok = Desktop.stop(previous)
    desktop = start_all(name)
    token = desktop.token

    for {path, headers} <- [
          {"/desk?lvn_desktop_token=wrong", []},
          {"/desk?lvn_desktop_token=#{String.duplicate("A", 43)}", []},
          {"/desk?lvn_desktop_token=#{previous.token}", []},
          {"/desk", [{"cookie", "#{Guard.cookie_name(desktop.port)}=#{previous.token}"}]},
          {"/desk", [{"cookie", "#{Guard.cookie_name(previous.port)}=#{previous.token}"}]},
          {"/desk", [{"cookie", "_lvn_desktop_token=#{token}"}]},
          {"/desk", [{"x-lvn-desktop-token", token}]},
          {"/desk", [{"authorization", "Bearer " <> token}]},
          {"/desk/#{token}", []},
          {"/#{token}/desk", []}
        ] do
      {status, _, body} = get(path_url(desktop, path), headers)
      assert {path, headers, status, body} == {path, headers, 403, "Forbidden"}
    end

    refute_received {:desktop_live_mounted, _}
  end

  test "only GET and HEAD can trade the token for the cookie", %{name: name} do
    desktop = start_all(name)

    {status, _} =
      raw(desktop.port, "POST", "/desk?lvn_desktop_token=#{desktop.token}", [
        {"Host", "127.0.0.1:#{desktop.port}"},
        {"Content-Length", "0"}
      ])

    assert status == 403
  end

  test "static files and the socket upgrade need the cookie", %{name: name} do
    desktop = start_all(name)

    {status, _, body} = get(path_url(desktop, "/live_view_native_ui.css"))
    assert {status, body} == {403, "Forbidden"}

    {status, head} = upgrade(desktop, [{"Origin", "http://127.0.0.1:#{desktop.port}"}])
    assert status == 403
    refute head =~ "101"

    # The same file is served with the cookie, so the path is real.
    {status, _, _} =
      get(path_url(desktop, "/live_view_native_ui.css"), [{"cookie", cookie(desktop)}])

    assert status == 200
  end

  test "the launch url sets a session cookie and redirects without the token", %{name: name} do
    desktop = start_all(name)

    {status, headers, _} = get(desktop.url)

    assert status == 302
    assert header(headers, "location") == ["/desk"]
    assert [set_cookie] = header(headers, "set-cookie")
    assert String.starts_with?(set_cookie, cookie(desktop) <> ";")
    assert set_cookie =~ "HttpOnly"
    assert set_cookie =~ "SameSite=Strict"
    assert set_cookie =~ "Path=/"
    refute set_cookie =~ ~r/expires/i
    refute set_cookie =~ ~r/max-age/i
    # Only the cookie carries the token; no other header has it or the
    # query parameter.
    for {name, value} <- headers, name != "set-cookie" do
      refute value =~ desktop.token
      refute value =~ "lvn_desktop_token"
    end

    refute_received {:desktop_live_mounted, _}
  end

  test "the redirect keeps the rest of the start path's query", %{name: name} do
    desktop = start_all(name, start: "/desk?tab=2")

    assert desktop.url ==
             "http://127.0.0.1:#{desktop.port}/desk?tab=2&lvn_desktop_token=#{desktop.token}"

    {302, headers, _} = get(desktop.url)
    assert header(headers, "location") == ["/desk?tab=2"]
  end

  test "with the cookie, the page renders and the socket upgrades", %{name: name} do
    desktop = start_all(name)

    {status, _, body} = get(path_url(desktop, "/desk"), [{"cookie", cookie(desktop)}])

    assert status == 200
    assert body =~ "desktop-live-ok"
    assert_received {:desktop_live_mounted, false}

    {status, _} =
      upgrade(desktop, [
        {"Cookie", cookie(desktop)},
        {"Origin", "http://127.0.0.1:#{desktop.port}"}
      ])

    assert status == 101
  end

  test "the endpoint's origin check refuses a socket from another origin", %{name: name} do
    desktop = start_all(name)

    {status, _} =
      upgrade(desktop, [{"Cookie", cookie(desktop)}, {"Origin", "http://evil.example"}])

    assert status == 403

    {status, _} =
      upgrade(desktop, [{"Cookie", cookie(desktop)}, {"Origin", "http://127.0.0.1:9999"}])

    assert status == 403
  end

  test "the Host header must name the loopback port", %{name: name} do
    desktop = start_all(name)
    port = desktop.port

    for host <- ["evil.example:#{port}", "127.0.0.1:#{port + 1}", "127.0.0.1", "localhost"] do
      {status, _} = raw(port, "GET", "/desk", [{"Host", host}, {"Cookie", cookie(desktop)}])
      assert {host, status} == {host, 403}
    end

    {status, _} =
      raw(port, "GET", desktop.url |> URI.parse() |> then(&"#{&1.path}?#{&1.query}"), [
        {"Host", "evil.example:#{port}"}
      ])

    assert status == 403
    refute_received {:desktop_live_mounted, _}

    {status, _} =
      raw(port, "GET", "/desk", [{"Host", "localhost:#{port}"}, {"Cookie", cookie(desktop)}])

    assert status == 200
    assert_received {:desktop_live_mounted, false}
  end

  test "the desktop cookie is removed before app code, other cookies are kept", %{name: name} do
    desktop = start_all(name)

    {200, _, _} =
      get(path_url(desktop, "/desk"), [{"cookie", "other=1; " <> cookie(desktop) <> "; more=2"}])

    assert_received {:desktop_request_cookies, ["other=1; more=2"]}

    {200, _, _} = get(path_url(desktop, "/desk"), [{"cookie", cookie(desktop)}])
    assert_received {:desktop_request_cookies, []}
  end

  test "logs never hold the token; a refused request logs one warning", %{name: name} do
    {desktop, log} =
      with_log([level: :debug], fn ->
        desktop = start_all(name)
        {302, _, _} = get(desktop.url)
        {200, _, _} = get(path_url(desktop, "/desk"), [{"cookie", cookie(desktop)}])
        {403, _, _} = get(path_url(desktop, "/desk"))
        {403, _, _} = get(path_url(desktop, "/desk/" <> desktop.token))
        desktop
      end)

    refute log =~ desktop.token
    refute log =~ "lvn_desktop_token"
    refute log =~ "_lvn_desktop_token_"

    refused = log |> String.split("\n") |> Enum.filter(&(&1 =~ "refused GET /desk"))

    assert length(refused) == 2
    assert Enum.all?(refused, &(&1 =~ "[warning]"))
    assert Enum.count(refused, &String.ends_with?(&1, "refused GET /desk")) == 1
  end

  test "the token is not in the application env, which is restored on stop", %{name: name} do
    before = Application.get_env(:live_view_native, DesktopEndpoint)
    desktop = start_runtime(name)
    port = desktop.port

    refute contains_token?(Application.get_all_env(:live_view_native), desktop.token)
    refute contains_token?(Application.get_all_env(:phoenix), desktop.token)

    env = Application.get_env(:live_view_native, DesktopEndpoint)
    assert env[:url][:host] == "127.0.0.1"
    assert env[:url][:port] == port
    assert env[:url][:scheme] == "http"
    assert env[:url][:path] == "/"
    assert env[:check_origin] == ["http://127.0.0.1:#{port}"]
    assert env[:server] == false

    :ok = Desktop.stop(desktop)
    assert Application.get_env(:live_view_native, DesktopEndpoint) == before
  end

  test "inspect hides the token", %{name: name} do
    desktop = start_runtime(name)
    text = inspect(desktop)

    refute text =~ desktop.token
    assert text =~ "**redacted**"
    assert text =~ "#{desktop.port}"
  end

  test "after stop the port refuses connections", %{name: name} do
    desktop = start_all(name)
    :ok = Desktop.stop(desktop)

    assert :gen_tcp.connect({127, 0, 0, 1}, desktop.port, [], 1_000) == {:error, :econnrefused}
    assert Process.whereis(name) == nil
    assert Desktop.stop(name) == :ok
  end

  test "refuses to start when the endpoint already runs", %{name: name} do
    start_supervised!(DesktopEndpoint)

    assert Desktop.start(endpoint: DesktopEndpoint, start: "/desk", name: name) ==
             {:error, :endpoint_already_started}

    assert Process.whereis(name) == nil
  end

  test "validates its options", %{name: name} do
    assert Desktop.start(endpoint: DesktopEndpoint, start: "desk", name: name) ==
             {:error, {:invalid_start, :must_start_with_slash}}

    assert_raise ArgumentError, ~r/:endpoint/, fn -> Desktop.start(start: "/desk") end
    assert Process.whereis(name) == nil
  end

  test "a second runtime with the same name is refused", %{name: name} do
    start_runtime(name)

    assert Desktop.start(endpoint: DesktopEndpoint, start: "/desk", name: name) ==
             {:error, :already_started}
  end

  test "can run in a supervision tree", %{name: name} do
    pid = start_supervised!({Desktop, endpoint: DesktopEndpoint, start: "/desk", name: name})

    assert Process.whereis(name) == pid
    desktop = Desktop.info(name)
    assert desktop.port > 0
    assert desktop.url =~ "lvn_desktop_token="
  end

  describe "Guard" do
    defmodule NeverEndpoint do
      def init(opts), do: opts

      def call(conn, _opts) do
        send(self(), :endpoint_called)
        Plug.Conn.send_resp(conn, 200, "app")
      end
    end

    defmodule HostEndpoint do
      def init(opts), do: opts

      def call(conn, _opts) do
        send(self(), {:endpoint_host, conn.host})
        # What an app compiled with force_ssl runs first, with the default
        # exclusion of Plug before 1.15 (only "localhost").
        conn = Plug.SSL.call(conn, Plug.SSL.init(exclude: [hosts: ["localhost"]]))
        send(self(), {:ssl_halted, conn.halted})
        if conn.halted, do: conn, else: Plug.Conn.send_resp(conn, 200, "app")
      end
    end

    defmodule StrictCSPEndpoint do
      def init(opts), do: opts

      def call(conn, _opts) do
        conn
        |> Plug.Conn.put_resp_header("content-security-policy", "script-src 'self'")
        |> Plug.Conn.send_resp(200, "app")
      end
    end

    # Plug.Test refuses put_req_header("host", ...); Cowboy does pass the
    # raw Host header in req_headers, which is what the guard reads.
    defp loopback_host(conn),
      do: %{conn | req_headers: [{"host", "127.0.0.1:4000"} | conn.req_headers]}

    setup do
      table = :ets.new(:guard_test, [:set, :protected])
      {:ok, opts: Guard.init(%{table: table, endpoint: NeverEndpoint}), table: table}
    end

    test "an accepted request reaches the endpoint as localhost, so force_ssl does not redirect (R-042)",
         %{table: table} do
      :ets.insert(table, {:guard, 4000, "tok"})
      opts = Guard.init(%{table: table, endpoint: HostEndpoint})

      # Without the guard's normalisation, that Plug.SSL redirects a
      # 127.0.0.1 request to https.
      plain =
        Plug.SSL.call(
          %{Plug.Test.conn(:get, "/desk") | host: "127.0.0.1"},
          Plug.SSL.init(exclude: [hosts: ["localhost"]])
        )

      assert plain.halted and plain.status == 301

      for host <- ["127.0.0.1:4000", "localhost:4000"] do
        conn =
          %{Plug.Test.conn(:get, "/desk") | host: "127.0.0.1"}
          |> Map.update!(:req_headers, &[{"host", host} | &1])
          |> Plug.Conn.put_req_header("cookie", "_lvn_desktop_token_4000=tok")
          |> Guard.call(opts)

        assert_received {:endpoint_host, "localhost"}
        assert_received {:ssl_halted, false}
        assert conn.status == 200
      end

      # A refused request never reaches the endpoint.
      %{Plug.Test.conn(:get, "/desk") | host: "127.0.0.1"}
      |> Map.update!(:req_headers, &[{"host", "evil.example:4000"} | &1])
      |> Plug.Conn.put_req_header("cookie", "_lvn_desktop_token_4000=tok")
      |> Guard.call(opts)

      refute_received {:endpoint_host, _}
    end

    test "refuses every request until the runtime is ready", %{opts: opts} do
      conn =
        Plug.Test.conn(:get, "/desk")
        |> loopback_host()
        |> Guard.call(opts)

      assert conn.halted
      assert conn.status == 403
      assert conn.resp_body == "Forbidden"
      refute_received :endpoint_called
    end

    test "passes a request with the cookie and drops a doubled-slash redirect", %{
      opts: opts,
      table: table
    } do
      :ets.insert(table, {:guard, 4000, "tok"})

      conn =
        Plug.Test.conn(:get, "/desk")
        |> loopback_host()
        |> Plug.Conn.put_req_header("cookie", "_lvn_desktop_token_4000=tok")
        |> Guard.call(opts)

      assert conn.status == 200
      assert_received :endpoint_called

      conn =
        Plug.Test.conn(:get, "/x?lvn_desktop_token=tok")
        |> Map.put(:request_path, "//evil.example/x")
        |> loopback_host()
        |> Guard.call(opts)

      assert conn.status == 302
      assert Plug.Conn.get_resp_header(conn, "location") == ["/evil.example/x"]

      conn =
        Plug.Test.conn(:get, "/x?lvn_desktop_token=tok")
        |> Map.put(:request_path, "/\\evil.example/x")
        |> loopback_host()
        |> Guard.call(opts)

      assert conn.status == 302
      assert Plug.Conn.get_resp_header(conn, "location") == ["/evil.example/x"]
    end

    test "lets the window's own scripts use eval() under the app's CSP", %{table: table} do
      :ets.insert(table, {:guard, 4000, "tok"})
      opts = Guard.init(%{table: table, endpoint: StrictCSPEndpoint})

      conn =
        Plug.Test.conn(:get, "/desk")
        |> loopback_host()
        |> Plug.Conn.put_req_header("cookie", "_lvn_desktop_token_4000=tok")
        |> Guard.call(opts)

      assert conn.status == 200

      assert Plug.Conn.get_resp_header(conn, "content-security-policy") == [
               "script-src 'self' 'unsafe-eval'"
             ]
    end

    test "a refused request logs method and path only", %{opts: opts, table: table} do
      :ets.insert(table, {:guard, 4000, "tok"})

      log =
        capture_log(fn ->
          Plug.Test.conn(:get, "/desk?secret=1")
          |> loopback_host()
          |> Plug.Conn.put_req_header("cookie", "_lvn_desktop_token_4000=nope")
          |> Guard.call(opts)
        end)

      assert log =~ "[warning]"
      assert log =~ "LiveViewNative.UI.Desktop refused GET /desk"
      refute log =~ "secret"
      refute log =~ "nope"
    end
  end
end
