defmodule LiveViewNative.UI.Widgets.TextButton do
  @moduledoc """
  The `"TextButton"` widget: a low-emphasis push button with no fill and
  no visible border, for secondary actions.

  Props:

    * `:label` (`:string`, required) - the visible text, which is also the
      accessible name (WCAG 2.5.3).
    * `:disabled` (`:boolean`, default `false`) - when `true` the button
      cannot be focused or activated.
    * `:width` (`:number`, optional) - the width in CSS pixels at the default
      text size. Renderers convert it to a unit that follows the user's text
      size.
    * `:action` (`:string`, optional) - the id of a
      `LiveViewNative.UI.Action` in the app's keymap, as text (`"save"` for
      the action `:save`). The action's effective hotkey triggers this
      button's `:on_press`, so `:on_press` must be bound. The hotkey lives in
      the keymap, never in the tree. See `docs/adr/R-061.md`.

  Events:

    * `:on_press` (no value) - the button was activated by a pointer, or by
      Enter or Space. A disabled button emits no `:on_press`.

  A `TextButton` has no children: its text comes from `:label` alone.

  `LiveViewNative.UI.HTMLRenderer` renders it as a native
  `<button class="lvn-button lvn-button--text" type="button">`, with the
  same `disabled`, `style`, `phx-*`, `aria-keyshortcuts` and hotkey hint
  output as `LiveViewNative.UI.Widgets.Button`. See `docs/adr/R-025.md`.

  ## Accessibility

    * **Role, name and state (4.1.2).** `role: :button`, named by `:label`,
      with a `disabled` state from `:disabled`. The visible text equals the
      name (2.5.3).
    * **Keyboard (2.1.1, 2.4.7).** A native button: Tab reaches it, Enter
      and Space activate it, and the shared focus ring shows on
      `:focus-visible`.
    * **Hotkeys (2.1.4).** Through `:action` and the app's keymap, where a
      user can turn the hotkey off or remap it.
    * **Contrast (1.4.3).** Primary text on the background, and on-primary
      text inside a `:primary` color container. A disabled button switches
      its transparent border to a dashed `--lvn-color-border` border, so
      the state is not shown by color alone (1.4.1).
  """

  use LiveViewNative.UI.WidgetDef, type: "TextButton"
  prop(:label, :string, required: true)
  prop(:disabled, :boolean, default: false)
  prop(:width, :number)
  prop(:action, :string)
  event(:on_press)

  accessibility(
    role: :button,
    name: {:prop, :label},
    state: [disabled: {:prop, :disabled}]
  )
end
