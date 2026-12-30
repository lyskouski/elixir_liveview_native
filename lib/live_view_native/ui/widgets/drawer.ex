defmodule LiveViewNative.UI.Widgets.Drawer do
  @moduledoc """
  The `"Drawer"` widget: a side panel with the app's navigation, opened by
  a menu button.

  Props:

    * `:label` (`:string`, required) - the accessible name of the
      navigation landmark, for example `"Menu"`. It cannot be blank.
    * `:selected` (`:string`, optional) - the `:value` of the current
      `LiveViewNative.UI.Widgets.NavigationItem`. When set, it must match
      one item.
    * `:open` (`:boolean`, default `false`) - whether the drawer is shown.
      The server owns it: set it from the opener's `:on_press` and from
      `:on_close`.
    * `:opener` (`:string`, optional) - the `id` of the button that opens
      the drawer, a widget with role `:button` and `:on_press`
      (`:unknown_opener`). It gets the expanded state, and focus goes back
      to it when the drawer closes.
    * `:close_label` (`:string`, default `"Close menu"`) - the visible text
      and accessible name of the drawer's close button. It cannot be
      blank.

  Events:

    * `:on_select` (`:string` value) - the user chose an item; the value
      is the item's `:value`, checked by `LiveViewNative.UI.App` as for a
      `TabBar`.
    * `:on_close` (no value) - the close button was pressed, or Escape
      inside the open drawer. Set `:open` to `false`. The HTML renderer
      requires it to be bound (`:drawer_without_on_close`).

  Its only children are `NavigationItem`s, at least one, with unique
  values. A `Drawer` needs an `id`. When `:open` is `false` nothing of it
  is rendered: no hidden subtree, the same as for screens that are not
  shown. It is not modal and does not trap focus. R-031 added modal
  overlays (`LiveViewNative.UI.Widgets.Dialog` and `BottomSheet`) but no
  modal drawer; one could reuse `LiveViewNative.UI.Overlay` later. See
  `docs/adr/R-030.md` and `docs/adr/R-031.md`.

  `LiveViewNative.UI.HTMLRenderer` renders an open drawer as:

  ```html
  <nav id="drawer" class="lvn-drawer" aria-label="Menu" phx-hook="LvnDrawer" data-lvn-opener="menu"><button class="lvn-drawer__close" type="button" phx-click="close" phx-value-lvn_widget="drawer" phx-value-lvn_event="on_close">Close menu</button>…items…</nav>
  ```

  and gives the opener `aria-expanded="true|false"`, and
  `aria-controls="<drawer id>"` while the drawer is open.

  ## Accessibility

    * **Role, name and state (1.3.1, 4.1.2).** `role: :navigation`, named
      by `:label`. The current item has `aria-current="page"`. The opener
      tells whether the drawer is expanded.
    * **Keyboard and focus (2.1.1, 2.1.2, 2.4.3).** When the drawer opens,
      the `LvnDrawer` hook moves focus to the current item, or the first
      item. Escape closes it, and focus goes back to the opener. Tab leaves
      the drawer: there is no focus trap.
    * **Hotkeys (2.1.4).** Through each item's `:action`.
    * **Not color alone (1.4.1).** The current item has an indicator and
      bold text.
  """

  use LiveViewNative.UI.WidgetDef, type: "Drawer"

  alias LiveViewNative.UI.Navigation

  prop(:label, :string, required: true)
  prop(:selected, :string)
  prop(:open, :boolean, default: false)
  prop(:opener, :string)
  prop(:close_label, :string, default: "Close menu")
  event(:on_select, value: :string)
  event(:on_close)

  accessibility(role: :navigation, name: {:prop, :label})

  @impl LiveViewNative.UI.WidgetDef
  def structure_errors(widget, context) do
    Navigation.__blank_errors__(widget, context,
      label: "the name of the navigation landmark",
      close_label: "the visible text and accessible name of the close button"
    ) ++
      Navigation.__bar_errors__(widget, context, 1, :infinity) ++
      Navigation.__opener_errors__(widget, context)
  end
end
