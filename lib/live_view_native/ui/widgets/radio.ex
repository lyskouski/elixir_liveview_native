defmodule LiveViewNative.UI.Widgets.Radio do
  @moduledoc """
  The `"Radio"` widget: one labelled option of a group, of which one can be
  chosen.

  Props:

    * `:label` (`:string`, required) - the visible label, which is also the
      accessible name (WCAG 2.5.3, 3.3.2). It cannot be blank.
    * `:group` (`:string`, required) - the name of the group. Radios with
      the same `:group` form one choice: at most one of them is checked,
      and the arrow keys move between them.
    * `:value` (`:string`, required) - the value this option stands for,
      sent by `:on_change`.
    * `:checked` (`:boolean`, default `false`) - whether this option is the
      chosen one. The server owns it. Two checked radios of one group in
      one tree are a render error.
    * `:disabled` (`:boolean`, default `false`) - when `true` the radio
      cannot be focused or chosen.
    * `:action` (`:string`, optional) - the id of a
      `LiveViewNative.UI.Action` in the app's keymap, as text. The action's
      effective hotkey chooses this radio exactly as a click does, so
      `:on_change` must be bound. See `docs/adr/R-061.md`.
    * `:field` (`:string`, optional) - the changeset key of the group. A
      `LiveViewNative.UI.Widgets.Form` puts that key's errors into
      `:error`. When absent, `:group` is used.
    * `:error` (`:string`, optional) - an error message for the group. A
      non-blank error makes the radio invalid and is its accessible
      description (WCAG 3.3.1). Every radio of an invalid group points to
      one message after the last of them. See `docs/adr/R-028.md`.

  Events:

    * `:on_change` (`:string`) - the user chose this radio; the value is its
      own `:value`. Choosing the radio that is already checked sends the
      event again. A disabled radio emits nothing.

  Store the value and set `checked: true` on the matching radio only. A
  `Radio` has no children.

  Radios are grouped by `:group` only. There is no group label yet, so put
  a `Text` that names the choice right before the radios.

  `LiveViewNative.UI.HTMLRenderer` renders it as a native radio button
  inside a `<label>`, with `:group` as its `name`:

  ```html
  <label class="lvn-radio"><input id="m" class="lvn-radio__input" type="radio" name="size" value="m">Medium</label>
  ```

  See `docs/adr/R-026.md`.

  ## Accessibility

    * **Role, name and state (1.3.1, 4.1.2).** `role: :radio`, named by
      `:label`, with `checked` and `disabled` states. The native `checked`
      and `disabled` attributes carry the state; the visible label equals
      the name (2.5.3), and clicking it chooses the radio. Screen readers
      announce "n of m" from the radios that share the group.
    * **Keyboard (2.1.1, 2.4.7).** A native radio button: Tab reaches the
      group, the arrow keys move between its radios and choose one, Space
      chooses the focused one, and a 2px focus outline shows on
      `:focus-visible`.
    * **Hotkeys (2.1.4).** Through `:action` and the app's keymap, where a
      user can turn the hotkey off or remap it.
    * **Contrast (1.4.1, 1.4.3, 1.4.11).** The label reaches 4.5:1, the
      checked fill 3:1. The dot is the browser's native shape, so the state
      is not shown by color alone; a disabled radio gets a dashed outline.
  """

  use LiveViewNative.UI.WidgetDef, type: "Radio"
  prop(:label, :string, required: true)
  prop(:group, :string, required: true)
  prop(:value, :string, required: true)
  prop(:checked, :boolean, default: false)
  prop(:disabled, :boolean, default: false)
  prop(:action, :string)
  prop(:field, :string)
  prop(:error, :string)
  event(:on_change, value: :string)

  accessibility(
    role: :radio,
    name: {:prop, :label},
    description: {:prop, :error},
    state: [
      checked: {:prop, :checked},
      disabled: {:prop, :disabled},
      invalid: {:present, :error}
    ]
  )
end
