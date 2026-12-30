defmodule LiveViewNative.UI.Widgets.DropdownItem do
  @moduledoc """
  The `"DropdownItem"` widget: one option of a
  `LiveViewNative.UI.Widgets.Dropdown`.

  Props:

    * `:label` (`:string`, required) - the visible text of the option, which
      is also its accessible name (WCAG 2.5.3). It cannot be blank.
    * `:value` (`:string`, required) - the value the option stands for. The
      `Dropdown` sends it with `:on_change` and compares its own `:value`
      with it. Values are unique within one dropdown.
    * `:disabled` (`:boolean`, default `false`) - when `true` the option is
      shown but cannot be chosen.

  A `DropdownItem` has no events and no children, and renders only as a
  child of a `Dropdown`; anywhere else it is a render error.

  `LiveViewNative.UI.HTMLRenderer` renders it as a native `<option>` inside
  its dropdown's `<select>`:

  ```html
  <option value="m" selected>Medium</option>
  ```

  See `docs/adr/R-027.md`.

  ## Accessibility

    * **Role, name and state (1.3.1, 4.1.2).** `role: :option`, named by
      `:label`, with a `disabled` state. The native `<option>` carries the
      name, the `selected` and the `disabled` state, and screen readers
      announce "n of m".
    * **Keyboard (2.1.1).** An option is not a tab stop; its dropdown is.
      The arrow keys and type-ahead of the `<select>` reach every enabled
      option.
    * **Hotkeys (2.1.4).** None: an option is chosen through its dropdown.
    * **Contrast (1.4.3).** The browser draws the option list in the
      system colors.
  """

  use LiveViewNative.UI.WidgetDef, type: "DropdownItem"
  prop(:label, :string, required: true)
  prop(:value, :string, required: true)
  prop(:disabled, :boolean, default: false)

  accessibility(
    role: :option,
    name: {:prop, :label},
    state: [disabled: {:prop, :disabled}]
  )
end
