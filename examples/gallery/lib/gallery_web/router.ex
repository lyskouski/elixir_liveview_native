defmodule GalleryWeb.Router do
  @moduledoc false
  use Phoenix.Router

  import Phoenix.Controller
  import Phoenix.LiveView.Router
  import Plug.Conn

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {GalleryWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  scope "/" do
    pipe_through :browser

    get "/", GalleryWeb.Router.RedirectToGallery, []

    # Both routes go to the same LiveView in one live_session, so a patch
    # between screens never remounts it (docs/adr/R-017.md).
    live_session :gallery do
      live "/gallery", GalleryWeb.GalleryLive
      live "/gallery/:screen", GalleryWeb.GalleryLive
    end
  end
end

defmodule GalleryWeb.Router.RedirectToGallery do
  @moduledoc "Redirects `/` to the gallery index at `/gallery`."
  @behaviour Plug

  @impl Plug
  @doc false
  def init(opts), do: opts

  @impl Plug
  @doc "Sends a redirect to `/gallery`."
  @spec call(Plug.Conn.t(), term()) :: Plug.Conn.t()
  def call(conn, _opts) do
    conn |> Phoenix.Controller.redirect(to: "/gallery") |> Plug.Conn.halt()
  end
end
