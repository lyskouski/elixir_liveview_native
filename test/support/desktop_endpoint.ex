defmodule LiveViewNativeTest.DesktopLive do
  # A LiveView for the desktop runtime tests (docs/adr/R-038.md). Its mount
  # tells the test process that app code ran.
  use Phoenix.LiveView

  @impl true
  def mount(_params, _session, socket) do
    if pid = Application.get_env(:live_view_native, :desktop_test_pid) do
      send(pid, {:desktop_live_mounted, connected?(socket)})
    end

    {:ok, socket}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <main><h1>desktop-live-ok</h1></main>
    """
  end
end

defmodule LiveViewNativeTest.DesktopErrorHTML do
  # Renders endpoint errors for LiveViewNativeTest.DesktopEndpoint.
  def render(template, _assigns), do: Phoenix.Controller.status_message_from_template(template)
end

defmodule LiveViewNativeTest.DesktopLayouts do
  # The root layout of the desktop test LiveView. It loads the Phoenix and
  # LiveView client from deps and connects the LiveSocket, so a real WebView
  # (the :wx test W6 in docs/adr/R-039.md) opens /live/websocket and the
  # LiveView mounts connected. It has no <title>.
  use Phoenix.Component

  def root(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html>
      <head>
        <meta charset="utf-8" />
        <meta name="csrf-token" content={Phoenix.Controller.get_csrf_token()} />
        <script src="/phoenix.min.js">
        </script>
        <script src="/phoenix_live_view.min.js">
        </script>
        <script>
          const csrf = document.querySelector("meta[name='csrf-token']").getAttribute("content");
          new LiveView.LiveSocket("/live", Phoenix.Socket, {params: {_csrf_token: csrf}}).connect();
        </script>
      </head>
      <body>
        {@inner_content}
      </body>
    </html>
    """
  end
end

defmodule LiveViewNativeTest.DesktopHotkeyLayouts do
  # R-064 (docs/adr/R-064.md, D10): the root layout of the hotkey e2e page.
  # Like DesktopLayouts, plus the UI hooks of live_view_native_ui.js, so the
  # LvnHotkeys hook handles key presses in the real WebView.
  use Phoenix.Component

  def root(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html>
      <head>
        <meta charset="utf-8" />
        <meta name="csrf-token" content={Phoenix.Controller.get_csrf_token()} />
        <link rel="stylesheet" href="/live_view_native_ui.css" />
        <script src="/phoenix.min.js">
        </script>
        <script src="/phoenix_live_view.min.js">
        </script>
        <script type="module">
          import * as Lvn from "/live_view_native_ui.js";
          const csrf = document.querySelector("meta[name='csrf-token']").getAttribute("content");
          const hooks = {LvnHotkeys: Lvn.LvnHotkeys, LvnEnvironment: Lvn.LvnEnvironment};
          new LiveView.LiveSocket("/live", Phoenix.Socket, {params: {_csrf_token: csrf}, hooks}).connect();
        </script>
      </head>
      <body>
        {@inner_content}
      </body>
    </html>
    """
  end
end

defmodule LiveViewNativeTest.DesktopRouter do
  use Phoenix.Router
  import Phoenix.LiveView.Router
  import Phoenix.Controller, only: [put_root_layout: 2, protect_from_forgery: 2]

  pipeline :browser do
    plug(:fetch_session)
    plug(:protect_from_forgery)
    plug(:put_root_layout, html: {LiveViewNativeTest.DesktopLayouts, :root})
    plug(:report_cookies)
  end

  pipeline :hotkeys do
    plug(:fetch_session)
    plug(:protect_from_forgery)
    plug(:put_root_layout, html: {LiveViewNativeTest.DesktopHotkeyLayouts, :root})
  end

  scope "/" do
    pipe_through(:browser)
    live("/desk", LiveViewNativeTest.DesktopLive)
  end

  scope "/" do
    pipe_through(:hotkeys)
    live("/hotkeys", LiveViewNativeTest.UI.HotkeyMenu.AppLive)
  end

  # Tells the test process which cookies reached app code.
  defp report_cookies(conn, _opts) do
    if pid = Application.get_env(:live_view_native, :desktop_test_pid) do
      send(pid, {:desktop_request_cookies, Plug.Conn.get_req_header(conn, "cookie")})
    end

    conn
  end
end

defmodule LiveViewNativeTest.DesktopEndpoint do
  # A plain Phoenix endpoint, as an app has it: a LiveView route, the /live
  # socket, static files and a cookie session. Its config is written by the
  # tests with Application.put_env/4.
  use Phoenix.Endpoint, otp_app: :live_view_native

  @session_options [
    store: :cookie,
    key: "_desktop_test_key",
    signing_salt: "desktopSalt1"
  ]

  socket("/live", Phoenix.LiveView.Socket, websocket: [connect_info: [session: @session_options]])

  plug(Plug.Static,
    at: "/",
    from: :live_view_native,
    gzip: false,
    only: ~w(live_view_native_ui.css live_view_native_ui.js)
  )

  # The LiveView client for the root layout (LiveViewNativeTest.DesktopLayouts).
  plug(Plug.Static, at: "/", from: :phoenix, gzip: false, only: ~w(phoenix.min.js))

  plug(Plug.Static,
    at: "/",
    from: :phoenix_live_view,
    gzip: false,
    only: ~w(phoenix_live_view.min.js)
  )

  plug(Plug.RequestId)
  plug(Plug.Telemetry, event_prefix: [:phoenix, :endpoint])
  plug(Plug.Session, @session_options)
  plug(LiveViewNativeTest.DesktopRouter)
end
