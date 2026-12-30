defmodule LiveViewNative.UI.Widgets.Chip do
  @moduledoc """
  The `"Chip"` widget: a compact label for a tag, a filter or an input,
  which can be pressed, toggled or removed.

  Props:

    * `:label` (`:string`, required) - the visible text and the accessible
      name of the chip's button. It cannot be blank.
    * `:icon` (an icon name of `LiveViewNative.UI.Icons`, optional) - a
      decorative glyph before the label.
    * `:selected` (`:boolean`, no default) - `nil` means the chip is not a
      toggle. `true` or `false` makes it a toggle button with a `pressed`
      state. A selected chip also shows a check mark, so the state is not
      shown by color alone. Only a chip that binds `:on_press` may set it
      (`:state_without_event`).
    * `:disabled` (`:boolean`, default `false`) - when `true` neither the
      chip nor its remove button can be pressed. Only a chip with a button
      may be disabled (`:state_without_event`).
    * `:action` (`:string`, optional) - the id of a
      `LiveViewNative.UI.Action` in the app's keymap; its effective hotkey
      presses the chip. It needs a bound `:on_press`.
    * `:delete_label` (`:string`, optional) - the accessible name of the
      remove button. Write the whole name, for example `"Remove Python"`,
      so it can be translated. It is required when `:on_delete` is bound
      (`:missing_required_prop`), and cannot be blank.
    * `:delete_action` (`:string`, optional) - the keymap action of the
      remove button. It needs a bound `:on_delete`.
    * `:delete_disabled` (`:boolean`, default `false`) - when `true` only
      the remove button cannot be pressed. `LiveViewNative.UI.App` sets it
      when the keymap disables `:delete_action`.

  Events:

    * `:on_press` (no value) - the chip was pressed. Binding it makes the
      chip a button. For a toggle, flip `:selected` in your handler.
    * `:on_delete` (no value) - the remove button was pressed. Binding it
      adds the remove button, a separate native button with its own name,
      hotkey and disabled state (the `part:` option of
      `LiveViewNative.UI.WidgetDef`).

  A chip that binds an event needs an `id`. A `Chip` has no children.
  See `docs/adr/R-032.md`.

  `LiveViewNative.UI.HTMLRenderer` renders a toggle chip with a remove
  button as:

  ```html
  <span class="lvn-chip lvn-chip--selected"><button id="py" class="lvn-chip__main" type="button" aria-pressed="true" phx-click="tag" phx-value-lvn_widget="py" phx-value-lvn_event="on_press"><svg class="lvn-icon lvn-chip__check" … aria-hidden="true">…</svg>Python</button><button class="lvn-chip__delete" type="button" aria-label="Remove Python" phx-click="untag" phx-value-lvn_widget="py" phx-value-lvn_event="on_delete"><svg … aria-hidden="true">…</svg></button></span>
  ```

  A chip without events is a `<span class="lvn-chip">` holding its text.

  ## Accessibility

    * **Role, name and state (1.1.1, 4.1.2).** A static chip is text. A
      pressable chip is a `:button` named by `:label`; a toggle chip adds
      the `pressed` state. The remove button is a separate `:button` named
      by `:delete_label`. Both buttons have the `disabled` state. Icons and
      the check mark are hidden from screen readers.
    * **Keyboard (2.1.1, 2.4.3, 2.4.7).** Both buttons are native
      `<button>` elements in Tab order, activated by Enter and Space, with
      the shared focus outline. A static chip is not a Tab stop.
    * **Hotkeys (2.1.4).** Through `:action` and `:delete_action`.
    * **Visual (1.4.1, 1.4.3, 1.4.11).** The label reaches 4.5:1, the
      outline 3:1. Selected shows a check mark and disabled a dashed
      outline.
  """

  use LiveViewNative.UI.WidgetDef, type: "Chip"

  alias LiveViewNative.UI.{Display, Icons, Navigation}

  prop(:label, :string, required: true)
  prop(:icon, {:one_of, Icons.names()})
  prop(:selected, :boolean)
  prop(:disabled, :boolean, default: false)
  prop(:action, :string)
  prop(:delete_label, :string)
  prop(:delete_action, :string)
  prop(:delete_disabled, :boolean, default: false)
  event(:on_press)

  event(:on_delete,
    part: [
      role: :button,
      name: {:prop, :delete_label},
      action: :delete_action,
      disabled: {:prop, :delete_disabled}
    ]
  )

  accessibility(
    role: :button,
    name: {:prop, :label},
    state: [disabled: {:prop, :disabled}, pressed: {:prop, :selected}],
    role_if: {:bound, :on_press},
    else_role: :text
  )

  @impl LiveViewNative.UI.WidgetDef
  def structure_errors(widget, context) do
    Navigation.__blank_errors__(widget, context,
      label: "the visible text and accessible name of the chip",
      delete_label: "the accessible name of the remove button"
    ) ++
      Display.__children_errors__(widget, context) ++
      Display.__chip_errors__(widget, context)
  end
end
