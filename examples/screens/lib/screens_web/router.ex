defmodule ScreensWeb.Router do
  @moduledoc false
  use Phoenix.Router

  import Phoenix.Controller
  import Phoenix.LiveView.Router
  import Plug.Conn

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {ScreensWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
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
