defmodule GalleryWeb.Endpoint do
  @moduledoc """
  The HTTP endpoint of the gallery example.

  There is no bundler. The browser loads `/assets/app.js` as an ES module,
  and that file imports the Phoenix, LiveView and `live_view_native` scripts
  straight from their `priv/static` folders, served below. The sample
  picture of the `Image`, `Avatar` and `Card` screens is served from
  `/images`.
  """
  use Phoenix.Endpoint, otp_app: :gallery

  @session_options [
    store: :cookie,
    key: "_gallery_key",
    signing_salt: "gallery-session",
    same_site: "Lax"
  ]

  socket "/live", Phoenix.LiveView.Socket, websocket: [connect_info: [session: @session_options]]

  # The example's own files: priv/static/assets/app.js and
  # priv/static/images/sample.svg.
  plug Plug.Static, at: "/", from: :gallery, only: ~w(assets images)

  # Stylesheet and hooks (LvnHotkeys, LvnScreen, ...) of the widget library.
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
  plug GalleryWeb.Router
end
