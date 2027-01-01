defmodule ScreensWeb.Router do
  @moduledoc false
  use Phoenix.Router

  import Phoenix.Controller
  import Phoenix.LiveView.Router
  import Plug.Conn

  # Content-Security-Policy: everything a page loads comes from this
  # server (/assets/app.js and the scripts it imports, the library
  # stylesheet, images) and the LiveView socket ('self' covers ws:/wss: on
  # the same host). 'unsafe-inline' is for styles only: the widget renderer
  # sets style="" attributes for layout and theming. 'unsafe-eval' is for
  # the desktop window: wxWebView runs its scripts (the page focus check in
  # LiveViewNative.UI.Window.WxBackend) through eval(). Inline scripts stay
  # blocked. A literal map, so Sobelow can read it.
  @secure_headers %{
    "content-security-policy" =>
      "default-src 'self'; script-src 'self' 'unsafe-eval'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; connect-src 'self'; object-src 'none'; base-uri 'self'; form-action 'self'; frame-ancestors 'self'"
  }

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {ScreensWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers, @secure_headers
  end

  scope "/" do
    pipe_through :browser

    get "/", ScreensWeb.Router.RedirectToScreens, []

    # Both routes go to the same LiveView in one live_session, so a patch
    # between screens never remounts it (docs/adr/R-017.md).
    live_session :screens do
      live "/screens", ScreensWeb.ScreensLive
      live "/screens/:screen", ScreensWeb.ScreensLive
    end
  end
end

defmodule ScreensWeb.Router.RedirectToScreens do
  @moduledoc "Redirects `/` to the screens host at `/screens`."
  @behaviour Plug

  @impl Plug
  @doc false
  def init(opts), do: opts

  @impl Plug
  @doc "Sends a redirect to `/screens`."
  @spec call(Plug.Conn.t(), term()) :: Plug.Conn.t()
  def call(conn, _opts) do
    conn |> Phoenix.Controller.redirect(to: "/screens") |> Plug.Conn.halt()
  end
end
