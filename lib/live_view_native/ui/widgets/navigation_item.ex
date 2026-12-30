defmodule LiveViewNative.UI.Widgets.NavigationItem do
  @moduledoc """
  The `"NavigationItem"` widget: one destination of a
  `LiveViewNative.UI.Widgets.BottomNavigationBar` or a
  `LiveViewNative.UI.Widgets.Drawer`.

  Props:

    * `:label` (`:string`, required) - the visible text and the accessible
      name of the item. It cannot be blank.
    * `:value` (`:string`, required) - what the item stands for, for
      example a screen name. The bar sends it with `:on_select`. Values are
      unique within one bar, and cannot be blank.
    * `:icon` (one of `LiveViewNative.UI.Icons.names/0`, optional) - a
      decorative glyph shown with the label.
    * `:disabled` (`:boolean`, default `false`) - when `true` the item
      cannot be focused or chosen.
    * `:action` (`:string`, optional) - the id of a
      `LiveViewNative.UI.Action` in the app's keymap. Its effective hotkey
      sends the bar's `:on_select` with this item's `:value`.
    * `:current` (`:boolean`, default `false`) - set from the parent's
      `:selected` by `LiveViewNative.UI.Navigation.resolve/1`; a value you
      set is replaced.

  A `NavigationItem` has no events and no children, and is valid only as a
  direct child of a `BottomNavigationBar` or a `Drawer`
  (`:misplaced_item`). See `docs/adr/R-030.md`.

  ## Accessibility

    * **Role, name and state (1.1.1, 4.1.2).** `role: :button`, named by
      `:label`, with `current` and `disabled` states. On the Web the current
      item has `aria-current="page"`. The icon is `aria-hidden`.
    * **Keyboard (2.1.1, 2.4.7).** A native button with the shared focus
      ring.
    * **Hotkeys (2.1.4).** Through `:action`, shown and exposed as for
      buttons, and remappable through the keymap.
  """

  use LiveViewNative.UI.WidgetDef, type: "NavigationItem"

  alias LiveViewNative.UI.Navigation

  prop(:label, :string, required: true)
  prop(:value, :string, required: true)
  prop(:icon, {:one_of, LiveViewNative.UI.Icons.names()})
  prop(:disabled, :boolean, default: false)
  prop(:action, :string)
  prop(:current, :boolean, default: false)

  accessibility(
    role: :button,
    name: {:prop, :label},
    state: [current: {:prop, :current}, disabled: {:prop, :disabled}]
  )

  @impl LiveViewNative.UI.WidgetDef
  def structure_errors(widget, context) do
    Navigation.__blank_errors__(widget, context,
      label: "its visible text and accessible name",
      value: "what the item sends when it is chosen"
    ) ++ Navigation.__item_errors__(widget, context, ["BottomNavigationBar", "Drawer"])
  end
end
