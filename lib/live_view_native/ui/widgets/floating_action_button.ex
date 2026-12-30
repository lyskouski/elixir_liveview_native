defmodule LiveViewNative.UI.Widgets.FloatingActionButton do
  @moduledoc """
  The `"FloatingActionButton"` widget: a prominent round button for a
  screen's main action, showing one glyph of `LiveViewNative.UI.Icons`,
  and the label next to it when extended.

  Props:

    * `:icon` (one of `LiveViewNative.UI.Icons.names/0`, required) - the
      glyph.
    * `:label` (`:string`, required) - the accessible name. It is visible
      only when `:extended` is `true`. It cannot be blank.
    * `:extended` (`:boolean`, default `false`) - when `true` the label is
      shown as text next to the icon.
    * `:disabled` (`:boolean`, default `false`) - when `true` the button
      cannot be focused or activated.
    * `:action` (`:string`, optional) - the id of a
      `LiveViewNative.UI.Action` in the app's keymap, as text. The action's
      effective hotkey triggers this button's `:on_press`, so `:on_press`
      must be bound. See `docs/adr/R-061.md`.

  Events:

    * `:on_press` (no value) - the button was activated by a pointer, or by
      Enter or Space. A disabled button emits no `:on_press`.

  A `FloatingActionButton` has no children: its content comes from `:icon`
  and `:label`. It does not float by itself: it renders where it sits in
  the tree, for example inside a `Stack` and `Positioned`. Docking it into
  a scaffold is roadmap item R-030.

  `LiveViewNative.UI.HTMLRenderer` renders it as a native
  `<button class="lvn-button lvn-button--fab" type="button"
  aria-label="<label>">` holding an `aria-hidden` glyph. When extended, the
  class list adds `lvn-button--fab-extended`, the label follows the glyph
  as text and there is no `aria-label`. See `docs/adr/R-025.md`.

  ## Accessibility

    * **Role, name and state (1.1.1, 2.5.3, 4.1.2).** `role: :button`, named
      by `:label`, with a `disabled` state from `:disabled`. The glyph is
      always `aria-hidden`. When extended, the visible text equals the name.
    * **Keyboard (2.1.1, 2.4.7).** A native button: Tab reaches it, Enter
      and Space activate it, and the shared focus ring shows on
      `:focus-visible`.
    * **Hotkeys (2.1.4).** Through `:action` and the app's keymap, where a
      user can turn the hotkey off or remap it.
    * **Contrast (1.4.3, 1.4.11).** On-primary glyph and text on a primary
      fill. A disabled button switches to a dashed border on the
      background (1.4.1).
  """

  use LiveViewNative.UI.WidgetDef, type: "FloatingActionButton"
  prop(:icon, {:one_of, LiveViewNative.UI.Icons.names()}, required: true)
  prop(:label, :string, required: true)
  prop(:extended, :boolean, default: false)
  prop(:disabled, :boolean, default: false)
  prop(:action, :string)
  event(:on_press)

  accessibility(
    role: :button,
    name: {:prop, :label},
    state: [disabled: {:prop, :disabled}]
  )
end
