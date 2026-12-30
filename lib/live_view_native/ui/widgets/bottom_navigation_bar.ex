defmodule LiveViewNative.UI.Widgets.BottomNavigationBar do
  @moduledoc """
  The `"BottomNavigationBar"` widget: the bar at the bottom of a page that
  switches between the app's top sections.

  Props:

    * `:label` (`:string`, required) - the accessible name of the
      navigation landmark, for example `"Main"`. It cannot be blank.
    * `:selected` (`:string`, optional) - the `:value` of the current
      `LiveViewNative.UI.Widgets.NavigationItem`. When set, it must match
      one item.

  Events:

    * `:on_select` (`:string` value) - the user chose an item; the value
      is the item's `:value`. `LiveViewNative.UI.App` rejects a value that
      is not the `:value` of an enabled item. Apply it with
      `LiveViewNative.UI.ScreenManager.select/2` or `{:select, value,
      screen}`.

  Its only children are 2 to 5 `NavigationItem`s with unique values
  (`:invalid_child`, `:too_few_items`, `:too_many_items`,
  `:duplicate_value`). See `docs/adr/R-030.md`.

  `LiveViewNative.UI.HTMLRenderer` renders it as:

  ```html
  <nav id="bottom" class="lvn-bottom-nav" aria-label="Main"><button id="bn-profile" class="lvn-nav-item lvn-nav-item--current" type="button" value="profile" aria-current="page" phx-click="pick" phx-value-lvn_widget="bottom" phx-value-lvn_event="on_select"><span class="lvn-nav-item__label">Profile</span></button>…</nav>
  ```

  ## Accessibility

    * **Role, name and state (1.3.1, 4.1.2).** `role: :navigation`, named
      by `:label`, so two navigation landmarks are told apart. The current
      item has `aria-current="page"`, and only that one.
    * **Keyboard (2.1.1).** Each item is a native button in Tab order;
      Enter and Space select it.
    * **Hotkeys (2.1.4).** Through each item's `:action`.
    * **Not color alone (1.4.1).** The current item has an indicator and
      bold text.
  """

  use LiveViewNative.UI.WidgetDef, type: "BottomNavigationBar"

  alias LiveViewNative.UI.Navigation

  prop(:label, :string, required: true)
  prop(:selected, :string)
  event(:on_select, value: :string)

  accessibility(role: :navigation, name: {:prop, :label})

  @impl LiveViewNative.UI.WidgetDef
  def structure_errors(widget, context) do
    Navigation.__blank_errors__(widget, context, label: "the name of the navigation landmark") ++
      Navigation.__bar_errors__(widget, context, 2, 5)
  end
end
