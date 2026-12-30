defmodule LiveViewNative.UI.Widgets.TabBar do
  @moduledoc """
  The `"TabBar"` widget: a row of tabs, of which one is selected, over a
  panel that shows the selected tab's content.

  Props:

    * `:label` (`:string`, required) - the accessible name of the tab
      list, for example `"Sections"`. It cannot be blank.
    * `:selected` (`:string`, optional) - the `:value` of the selected
      `LiveViewNative.UI.Widgets.Tab`. When set, it must match one tab
      (`:unknown_selected`). For tabs over a screen manager, set it to
      `Atom.to_string(ScreenManager.current(manager).name)`.
    * `:panel` (`:string`, required) - the `id` of the widget in the same
      tree that shows the selected tab's content, a layout container such
      as a `Column` (role `:generic`).

  Events:

    * `:on_select` (`:string` value) - the user chose a tab; the value is
      the tab's `:value`. The value comes from the client:
      `LiveViewNative.UI.App` rejects a value that is not the `:value` of
      an enabled tab. Apply it to a screen manager with
      `LiveViewNative.UI.ScreenManager.select/2`, or return
      `{:select, value, screen}` from a screen.

  Its only children are `Tab`s, at least one, with unique values
  (`:invalid_child`, `:too_few_items`, `:duplicate_value`). A `TabBar`
  needs an `id`. See `docs/adr/R-030.md`.

  `LiveViewNative.UI.HTMLRenderer` renders it as:

  ```html
  <div id="tabs" class="lvn-tab-bar" role="tablist" aria-label="Sections" phx-hook="LvnTabs"><button id="tab-profile" class="lvn-tab lvn-tab--selected" type="button" role="tab" value="profile" tabindex="0" aria-selected="true" aria-controls="section" phx-click="pick" phx-value-lvn_widget="tabs" phx-value-lvn_event="on_select"><span class="lvn-tab__label">Profile</span></button>…</div>
  ```

  and gives the panel `role="tabpanel"`, `aria-labelledby="<selected tab
  id>"` (or `aria-label="<label>"` when no tab is selected or the tab has
  no `id`) and `tabindex="0"`.

  ## Accessibility

    * **Role, name and state (1.3.1, 4.1.2).** `role: :tablist`, named by
      `:label`. Each tab is a `role="tab"` button with `aria-selected` and
      `aria-controls` pointing to the panel, and the panel is a
      `tabpanel` named by the selected tab.
    * **Keyboard (2.1.1, 2.4.3, 2.4.7).** Every tab is a native button, so
      Enter and Space select it. Without JavaScript every enabled tab is a
      Tab stop. The `LvnTabs` hook turns this into one Tab stop with a
      roving `tabindex`: the arrow keys (mirrored in right-to-left text),
      Home and End move focus between enabled tabs without selecting; Enter
      or Space selects (manual activation, because a selection asks the
      server). Disabled tabs are skipped.
    * **Status (4.1.3).** When a selection switches a child screen manager,
      `LiveViewNative.UI.ScreenHost` announces the new section's title and
      keeps focus on the pressed tab.
    * **Hotkeys (2.1.4).** Through each tab's `:action`.
    * **Not color alone (1.4.1).** The selected tab has an underline and
      bold text.
  """

  use LiveViewNative.UI.WidgetDef, type: "TabBar"

  alias LiveViewNative.UI.Navigation

  prop(:label, :string, required: true)
  prop(:selected, :string)
  prop(:panel, :string, required: true)
  event(:on_select, value: :string)

  accessibility(role: :tablist, name: {:prop, :label})

  @impl LiveViewNative.UI.WidgetDef
  def structure_errors(widget, context) do
    Navigation.__blank_errors__(widget, context, label: "the accessible name of the tab list") ++
      Navigation.__bar_errors__(widget, context, 1, :infinity) ++
      Navigation.__panel_errors__(widget, context)
  end
end
