defmodule LiveViewNative.UI.Widgets.Switch do
  @moduledoc """
  The `"Switch"` widget: a labelled on/off switch, for a setting that takes
  effect at once.

  Props:

    * `:label` (`:string`, required) - the visible label, which is also the
      accessible name (WCAG 2.5.3, 3.3.2). It cannot be blank.
    * `:checked` (`:boolean`, default `false`) - whether the switch is on.
      The server owns it: store the value of each `:on_change` in your
      assigns and pass it back here.
    * `:disabled` (`:boolean`, default `false`) - when `true` the switch
      cannot be focused or toggled.
    * `:action` (`:string`, optional) - the id of a
      `LiveViewNative.UI.Action` in the app's keymap, as text. The action's
      effective hotkey toggles the switch exactly as a click does, so
      `:on_change` must be bound. See `docs/adr/R-061.md`.
    * `:field` (`:string`, optional) - the changeset key of this field. A
      `LiveViewNative.UI.Widgets.Form` puts that key's errors into
      `:error`. When absent, the widget's `id` is used.
    * `:error` (`:string`, optional) - an error message shown with the
      field. A non-blank error makes the field invalid and is its
      accessible description (WCAG 3.3.1). See `docs/adr/R-028.md`.

  Events:

    * `:on_change` (`:boolean`) - the user toggled the switch; the value is
      the new state (`not checked`). A disabled switch emits nothing.

  Always store the new value: the browser shows the toggled switch at
  once. A `Switch` has no children.

  `LiveViewNative.UI.HTMLRenderer` renders it as a native checkbox with
  `role="switch"` inside a `<label>`, so screen readers say on/off:

  ```html
  <label class="lvn-switch"><input id="n" class="lvn-switch__input" type="checkbox" role="switch">Notifications</label>
  ```

  See `docs/adr/R-026.md`.

  ## Accessibility

    * **Role, name and state (1.3.1, 4.1.2).** `role: :switch`, named by
      `:label`, with `checked` and `disabled` states. The native `checked`
      and `disabled` attributes carry the state; the visible label equals
      the name (2.5.3), and clicking it toggles the switch.
    * **Keyboard (2.1.1, 2.4.7).** A native checkbox: Tab reaches it, Space
      toggles it, and a 2px focus outline shows on `:focus-visible`.
    * **Hotkeys (2.1.4).** Through `:action` and the app's keymap, where a
      user can turn the hotkey off or remap it.
    * **Contrast (1.4.1, 1.4.3, 1.4.11).** The label reaches 4.5:1, the
      track, its border and the thumb 3:1. The thumb sits left when off and
      right when on, so the state is not shown by color alone; a disabled
      switch gets a dashed border.
  """

  use LiveViewNative.UI.WidgetDef, type: "Switch"
  prop(:label, :string, required: true)
  prop(:checked, :boolean, default: false)
  prop(:disabled, :boolean, default: false)
  prop(:action, :string)
  prop(:field, :string)
  prop(:error, :string)
  event(:on_change, value: :boolean)

  accessibility(
    role: :switch,
    name: {:prop, :label},
    description: {:prop, :error},
    state: [
      checked: {:prop, :checked},
      disabled: {:prop, :disabled},
      invalid: {:present, :error}
    ]
  )
end
