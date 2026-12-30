defmodule LiveViewNative.UI.Widgets.IconButton do
  @moduledoc """
  The `"IconButton"` widget: a push button that shows one glyph of the
  bundled icon set, `LiveViewNative.UI.Icons`, and no text. For toolbars.

  Props:

    * `:icon` (one of `LiveViewNative.UI.Icons.names/0`, required) - the
      glyph.
    * `:label` (`:string`, required) - the accessible name. It is not
      visible, because the button shows only an icon, but screen readers
      read it. It cannot be blank. For a visible description, wrap the
      button in a `LiveViewNative.UI.Widgets.Tooltip` (`docs/adr/R-031.md`).
    * `:disabled` (`:boolean`, default `false`) - when `true` the button
      cannot be focused or activated.
    * `:action` (`:string`, optional) - the id of a
      `LiveViewNative.UI.Action` in the app's keymap, as text. The action's
      effective hotkey triggers this button's `:on_press`, so `:on_press`
      must be bound. See `docs/adr/R-061.md`.

  Events:

    * `:on_press` (no value) - the button was activated by a pointer, or by
      Enter or Space. A disabled button emits no `:on_press`.

  An `IconButton` has no children: its content comes from `:icon` and
  `:label`.

  `LiveViewNative.UI.HTMLRenderer` renders it as a native
  `<button class="lvn-button lvn-button--icon" type="button"
  aria-label="<label>">` holding
  `<svg class="lvn-icon" viewBox="0 0 24 24" focusable="false"
  aria-hidden="true">`. See `docs/adr/R-025.md`.

  ## Accessibility

    * **Role, name and state (1.1.1, 4.1.2).** `role: :button`, named by
      `:label` through `aria-label`, with a `disabled` state from
      `:disabled`. The glyph is `aria-hidden`, so it is not read twice.
    * **Keyboard (2.1.1, 2.4.7).** A native button: Tab reaches it, Enter
      and Space activate it, and the shared focus ring shows on
      `:focus-visible`.
    * **Hotkeys (2.1.4).** Through `:action` and the app's keymap, where a
      user can turn the hotkey off or remap it.
    * **Contrast (1.4.11).** The glyph is drawn in the primary color on the
      background, or on-primary inside a `:primary` color container. A
      disabled button gets a dashed `--lvn-color-border` border, so the
      state is not shown by color alone (1.4.1).
  """

  use LiveViewNative.UI.WidgetDef, type: "IconButton"
  prop(:icon, {:one_of, LiveViewNative.UI.Icons.names()}, required: true)
  prop(:label, :string, required: true)
  prop(:disabled, :boolean, default: false)
  prop(:action, :string)
  event(:on_press)

  accessibility(
    role: :button,
    name: {:prop, :label},
    state: [disabled: {:prop, :disabled}]
  )
end
