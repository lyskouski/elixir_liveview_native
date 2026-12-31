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

defmodule LiveViewNativeTest.DesktopRouter do
  use Phoenix.Router
  import Phoenix.LiveView.Router

  pipeline :browser do
    plug(:fetch_session)
    plug(:report_cookies)
  end

  scope "/" do
    pipe_through(:browser)
    live("/desk", LiveViewNativeTest.DesktopLive)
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
    only: ~w(live_view_native_ui.css)
  )

  plug(Plug.RequestId)
  plug(Plug.Telemetry, event_prefix: [:phoenix, :endpoint])
  plug(Plug.Session, @session_options)
  plug(LiveViewNativeTest.DesktopRouter)
end
