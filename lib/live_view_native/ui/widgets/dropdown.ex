defmodule LiveViewNative.UI.Widgets.Dropdown do
  @moduledoc """
  The `"Dropdown"` widget: a labelled control that picks one item of a list.

  Props:

    * `:label` (`:string`, required) - the visible label, which is also the
      accessible name (WCAG 2.5.3, 3.3.2). It cannot be blank.
    * `:value` (`:string`, optional) - the `:value` of the chosen
      `LiveViewNative.UI.Widgets.DropdownItem`. The server owns it: store the
      value of each `:on_change` in your assigns and pass it back here. When
      set, it must match one of the items.
    * `:placeholder` (`:string`, optional) - the text shown while no item is
      chosen (`:value` absent).
    * `:disabled` (`:boolean`, default `false`) - when `true` the dropdown
      cannot be focused or changed.
    * `:field` (`:string`, optional) - the changeset key of this field. A
      `LiveViewNative.UI.Widgets.Form` puts that key's errors into
      `:error`. When absent, the widget's `id` is used.
    * `:error` (`:string`, optional) - an error message shown with the
      field. A non-blank error makes the field invalid and is its
      accessible description (WCAG 3.3.1). See `docs/adr/R-028.md`.

  Events:

    * `:on_change` (`:string`) - the user chose an item; the value is the
      item's `:value`. A disabled dropdown emits nothing.

  The items are `LiveViewNative.UI.Widgets.DropdownItem` children, one per
  option, so they can be written in a `~LVN` template. A dropdown needs at
  least one item, item values must be unique, and any other child is a
  render error.

  `LiveViewNative.UI.HTMLRenderer` renders it as a native `<select>` inside
  a `<label class="lvn-dropdown">`:

  ```html
  <label class="lvn-dropdown"><span class="lvn-dropdown__label">Size</span><select id="size" class="lvn-dropdown__select"><option value="s">Small</option><option value="m" selected>Medium</option></select></label>
  ```

  With no `:value`, a first disabled `<option value="">` holds the
  placeholder, so the browser never shows an item the server has not
  chosen. A dropdown that binds an event is wrapped in a
  `<form class="lvn-dropdown__form">`; see `docs/adr/R-027.md`.

  ## Accessibility

    * **Role, name, value and state (1.3.1, 3.3.2, 4.1.2).**
      `role: :combobox`, named by `:label`, with the chosen item's `:value`
      as its value in `LiveViewNative.UI.TestRenderer` and a `disabled`
      state. Screen readers announce the chosen item's label. Each item is
      a native `<option>` with its own name and `disabled` state.
    * **Keyboard (2.1.1, 2.4.7).** A native `<select>`: Tab reaches it, the
      arrow keys and type-ahead change the choice, Alt+Down or Space opens
      the list, and a 2px focus outline shows on `:focus-visible`.
    * **Hotkeys (2.1.4).** A `Dropdown` has no `:action`: choosing an item is
      not one fixed action. While it has focus, single-character app
      hotkeys are ignored, so type-ahead works, and `assert_accessible/2`
      reports hotkeys that clash with text editing, such as Ctrl+A.
    * **Contrast (1.4.1, 1.4.3, 1.4.11).** The label and the text reach
      4.5:1, the 2px border 3:1. A disabled dropdown gets a dashed border,
      so the state is not shown by color alone.
  """

  use LiveViewNative.UI.WidgetDef, type: "Dropdown"
  prop(:label, :string, required: true)
  prop(:value, :string)
  prop(:placeholder, :string)
  prop(:disabled, :boolean, default: false)
  prop(:field, :string)
  prop(:error, :string)
  event(:on_change, value: :string)

  accessibility(
    role: :combobox,
    name: {:prop, :label},
    value: {:prop, :value},
    description: {:prop, :error},
    state: [disabled: {:prop, :disabled}, invalid: {:present, :error}]
  )
end
