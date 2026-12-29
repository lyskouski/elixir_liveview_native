defmodule LiveViewNative.UI.Widgets.Button do
  @moduledoc """
  The `"Button"` widget: a push button.

  Props:

    * `:label` (`:string`, required) - the visible text, which is also the
      accessible name (WCAG 2.5.3).
    * `:disabled` (`:boolean`, default `false`) - when `true` the button
      cannot be focused or activated.
    * `:variant` (`:filled` or `:outlined`, default `:filled`) - the visual
      style.
    * `:width` (`:number`, optional) - the width in CSS pixels at the default
      text size. Renderers convert it to a unit that follows the user's text
      size.
    * `:action` (`:string`, optional) - the id of a
      `LiveViewNative.UI.Action` in the app's keymap, as text (`"save"` for
      the action `:save`). The action's effective hotkey triggers this
      button's `:on_press`, so `:on_press` must be bound. The hotkey itself
      lives in the `LiveViewNative.UI.Action.Keymap` that
      `c:LiveViewNative.UI.App.keymap/1` returns, never in the tree, so
      remapping or turning it off does not change the tree. Rendering a
      `Button` with `:action` without a keymap, or with an id the keymap
      does not have, is a render error (`:unknown_action`). See
      `docs/adr/R-061.md`.

  Events:

    * `:on_press` (no value) - the button was activated by a pointer, or by
      Enter or Space. Bind it with `events: [on_press: "handler"]` or the
      template attribute `on_press="handler"`. A disabled button emits no
      `:on_press`. The handler receives a `%LiveViewNative.UI.Event{}`.

  Accessibility: `role: :button`, named by `:label`, with a `disabled`
  state from `:disabled`.

  `LiveViewNative.UI.HTMLRenderer` renders it as a native
  `<button class="lvn-button lvn-button--<variant>" type="button">`, adds
  the `disabled` attribute when `:disabled` is `true` and
  `style="width:<width/16>rem"` when `:width` is set. A bound `:on_press`
  on an enabled button adds `phx-click` and two `phx-value-*` attributes.
  A `Button` must have no children: its visible text comes from `:label`
  alone. With an `:action` whose `:web` hotkey is on, it also gets
  `aria-keyshortcuts` and a visible hint
  `<kbd class="lvn-hotkey" aria-hidden="true">` after the label.
  """

  use LiveViewNative.UI.WidgetDef, type: "Button"
  prop(:label, :string, required: true)
  prop(:disabled, :boolean, default: false)
  prop(:variant, {:one_of, [:filled, :outlined]}, default: :filled)
  prop(:width, :number)
  prop(:action, :string)
  event(:on_press)

  accessibility(
    role: :button,
    name: {:prop, :label},
    state: [disabled: {:prop, :disabled}]
  )
end
