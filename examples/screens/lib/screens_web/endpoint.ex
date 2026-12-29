defmodule ScreensWeb.Endpoint do
  @moduledoc """
  The HTTP endpoint of the screens example.

  There is no bundler. The browser loads `/assets/app.js` as an ES module,
  and that file imports the Phoenix, LiveView and `live_view_native` scripts
  straight from their `priv/static` folders, served below.
  """
  use Phoenix.Endpoint, otp_app: :screens

  @session_options [
    store: :cookie,
    key: "_screens_key",
    signing_salt: "screens-session",
    same_site: "Lax"
  ]

  socket "/live", Phoenix.LiveView.Socket, websocket: [connect_info: [session: @session_options]]

  # The example's own files: priv/static/assets/app.js.
  plug Plug.Static, at: "/", from: :screens, only: ~w(assets)

  # Stylesheet and hooks (LvnHotkeys, LvnScreen) of the widget library.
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
  plug ScreensWeb.Router
end
