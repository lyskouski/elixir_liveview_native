defmodule LiveViewNative.UI.Widgets.AppBar do
  @moduledoc """
  The `"AppBar"` widget: the bar at the top of a page, with the page title
  and the page's actions.

  Props:

    * `:title` (`:string`, required) - the page title, shown as the page's
      heading. It is also the accessible name of the bar, so it cannot be
      blank (`:blank_prop`).

  Children are the bar's actions, any button widgets such as an
  `LiveViewNative.UI.Widgets.IconButton`, placed after the title. An
  `AppBar` has no events.

  Put it in a `LiveViewNative.UI.Widgets.Scaffold`. It is allowed
  elsewhere, but HTML exposes a `<header>` as the page banner only outside
  `<main>`. See `docs/adr/R-030.md`.

  `LiveViewNative.UI.HTMLRenderer` renders it as:

  ```html
  <header class="lvn-app-bar"><h1 class="lvn-app-bar__title">Settings</h1><div class="lvn-app-bar__actions">…actions…</div></header>
  ```

  The actions `<div>` is left out when there are none.

  ## Accessibility

    * **Role and name (1.3.1, 2.4.2, 4.1.2).** `role: :banner`, named by
      `:title`. The title is the page's level 1 heading, so screen reader
      users can jump to it. No `role` attribute is written: `<header>`
      outside `<main>` is the banner landmark already.
    * **Keyboard (2.1.1, 2.4.3).** The actions are native buttons in DOM
      order after the title.
    * **Contrast (1.4.3, 1.4.11).** The title is text on the surface color
      (4.5:1 in both theme variants), and the bar's bottom border reaches
      3:1.
    * **Reflow (1.4.4, 1.4.10).** The title uses the theme's title size in
      `rem` and wraps; the actions wrap onto a new line on narrow screens.
  """

  use LiveViewNative.UI.WidgetDef, type: "AppBar"

  alias LiveViewNative.UI.Navigation

  prop(:title, :string, required: true)

  accessibility(role: :banner, name: {:prop, :title})

  @impl LiveViewNative.UI.WidgetDef
  def structure_errors(widget, context) do
    Navigation.__blank_errors__(widget, context, title: "the page heading and the bar's name")
  end
end
