defmodule CounterWeb.Endpoint do
  @moduledoc """
  The HTTP endpoint of the counter example.

  There is no bundler. The browser loads `/assets/app.js` as an ES module,
  and that file imports the Phoenix, LiveView and `live_view_native` scripts
  straight from their `priv/static` folders, served below.
  """
  use Phoenix.Endpoint, otp_app: :counter

  @session_options [
    store: :cookie,
    key: "_counter_key",
    signing_salt: "counter-session",
    same_site: "Lax"
  ]

  socket "/live", Phoenix.LiveView.Socket, websocket: [connect_info: [session: @session_options]]

  # The example's own files: priv/static/assets/app.js.
  plug Plug.Static, at: "/", from: :counter, only: ~w(assets)

  # Stylesheet and hotkey hook of the widget library.
  plug Plug.Static,
    at: "/live_view_native_ui",
    from: {:live_view_native, "priv/static"},
    only: ~w(live_view_native_ui.css live_view_native_ui.js)

  plug Plug.Static, at: "/vendor", from: {:phoenix, "priv/static"}, only: ~w(phoenix.mjs)

  plug Plug.Static,
    at: "/vendor",
    from: {:phoenix_live_view, "priv/static"},
    only: ~w(phoenix_live_view.esm.js)

  plug Plug.RequestId

  plug Plug.Parsers,
    parsers: [:urlencoded, :multipart, :json],
    pass: ["*/*"],
    json_decoder: Phoenix.json_library()

  plug Plug.MethodOverride
  plug Plug.Head
  plug Plug.Session, @session_options
  plug CounterWeb.Router
end
