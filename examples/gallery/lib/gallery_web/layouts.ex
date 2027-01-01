defmodule GalleryWeb.Layouts do
  @moduledoc """
  The root layout of the gallery example.

  It sets the page language and title (WCAG 3.1.1, 2.4.2), links only the
  library stylesheet, and uses a viewport tag that allows zoom (no
  `maximum-scale`, no `user-scalable=no`; 1.4.4). The title is the current
  screen's title, which the screen host keeps in `:page_title`. When no
  screen sets one, it is the app name from the `ui:` manifest in `mix.exs`,
  read with `LiveViewNative.UI.Project.current/0` (docs/adr/R-092.md).
  `viewport-fit=cover` lets browsers report the safe-area insets that the
  `SafeArea` widget pads by (docs/adr/R-093.md).

  Unlike the screens example, the body has **no** `<main>`: every gallery
  screen is a `Scaffold`, and the `Scaffold` renders the page's only `main`
  landmark (docs/adr/R-037.md). A second `<main>` would give screen reader
  users two main landmarks.
  """
  use Phoenix.Component

  @doc "Renders the HTML document around a LiveView."
  @spec root(map()) :: Phoenix.LiveView.Rendered.t()
  def root(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
        <meta name="csrf-token" content={Phoenix.Controller.get_csrf_token()} />
        <.live_title default={LiveViewNative.UI.Project.current().name}>{assigns[:page_title]}</.live_title>
        <LiveViewNative.UI.App.stylesheet />
        <script type="module" src="/assets/app.js">
        </script>
      </head>
      <body>
        {@inner_content}
      </body>
    </html>
    """
  end
end
