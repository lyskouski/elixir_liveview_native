defmodule LiveViewNative.UI.Widgets.Scaffold do
  @moduledoc """
  The `"Scaffold"` widget: the shell of one page, with a top app bar, an
  optional side drawer, the body, an optional bottom navigation bar and an
  optional floating action button.

  A `Scaffold` has no props and no events. Its children are sorted by
  type (`LiveViewNative.UI.Navigation.slots/1`):

    * at most one `LiveViewNative.UI.Widgets.AppBar`, one
      `LiveViewNative.UI.Widgets.Drawer`, one
      `LiveViewNative.UI.Widgets.BottomNavigationBar` and one
      `LiveViewNative.UI.Widgets.FloatingActionButton` go into their slots;
    * every other child is the body, in order.

  `LiveViewNative.UI.WidgetDef.validate_tree/2` reports a second child of a
  slot type (`:duplicate_slot`, with `first_path`), a `Scaffold` inside a
  `Scaffold` (`:nested_scaffold`) and a `Scaffold` with no body
  (`:empty_body`). The child screens of a shell render their content
  without a `Scaffold` of their own. See `docs/adr/R-030.md`.

  `LiveViewNative.UI.HTMLRenderer` renders the slots in this order,
  whatever the order of the children:

  ```html
  <div class="lvn-scaffold">[AppBar][Drawer when open]<main class="lvn-scaffold__body">…body…</main>[BottomNavigationBar]<div class="lvn-scaffold__fab">[FloatingActionButton]</div></div>
  ```

  ## Accessibility

    * **Role (1.3.1, 4.1.2).** `role: :generic`: the shell itself has no
      meaning, its parts are landmarks. The body is the page's one `main`
      landmark (`<main>` on the Web), the `AppBar` is the `banner`, and the
      bars are `navigation` landmarks named by their labels. Because a
      `Scaffold` can't hold another one, a page never has two `main`
      landmarks.
    * **Focus order (2.4.3).** The order is app bar, drawer, body, bottom
      bar, floating action button, so the drawer comes right after the
      button that opens it and the main action comes last.
    * **Reflow (1.4.10).** The bars wrap their content; nothing has a
      fixed height.
  """

  use LiveViewNative.UI.WidgetDef, type: "Scaffold"

  alias LiveViewNative.UI.Navigation

  accessibility(role: :generic)

  @impl LiveViewNative.UI.WidgetDef
  def structure_errors(widget, context), do: Navigation.__scaffold_errors__(widget, context)
end
