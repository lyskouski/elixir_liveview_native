defmodule LiveViewNative.UI.Widgets.Tab do
  @moduledoc """
  The `"Tab"` widget: one tab of a `LiveViewNative.UI.Widgets.TabBar`.

  Props:

    * `:label` (`:string`, required) - the visible text and the accessible
      name of the tab. It cannot be blank.
    * `:value` (`:string`, required) - what the tab stands for, for example
      a screen name such as `"security"`. The `TabBar` sends it with
      `:on_select`. Values are unique within one bar, and cannot be blank.
    * `:icon` (one of `LiveViewNative.UI.Icons.names/0`, optional) - a glyph
      shown before the label. It is decorative: the name always comes from
      `:label`.
    * `:disabled` (`:boolean`, default `false`) - when `true` the tab
      cannot be focused or selected.
    * `:action` (`:string`, optional) - the id of a
      `LiveViewNative.UI.Action` in the app's keymap. Its effective hotkey
      sends the `TabBar`'s `:on_select` with this tab's `:value`, so the bar
      must bind `:on_select`. See `docs/adr/R-061.md`.
    * `:selected` (`:boolean`, default `false`) - set from the parent's
      `:selected` by `LiveViewNative.UI.Navigation.resolve/1`; a value you
      set is replaced.

  A `Tab` has no events and no children, and is valid only as a direct
  child of a `TabBar` (`:misplaced_item`). Give each tab an `id`, so the
  panel can be named by the selected tab. See `docs/adr/R-030.md`.

  ## Accessibility

    * **Role, name and state (1.1.1, 4.1.2).** `role: :tab`, named by
      `:label`, with `selected` and `disabled` states. The icon is
      `aria-hidden`.
    * **Keyboard (2.1.1, 2.4.7).** A native button with the shared focus
      ring; see `TabBar` for the arrow keys.
    * **Hotkeys (2.1.4).** Through `:action`: the hotkey is shown in the tab
      and exposed with `aria-keyshortcuts`, and the user can remap or turn
      it off through the keymap.
    * **Not color alone (1.4.1).** The selected tab has an underline and
      bold text.
  """

  use LiveViewNative.UI.WidgetDef, type: "Tab"

  alias LiveViewNative.UI.Navigation

  prop(:label, :string, required: true)
  prop(:value, :string, required: true)
  prop(:icon, {:one_of, LiveViewNative.UI.Icons.names()})
  prop(:disabled, :boolean, default: false)
  prop(:action, :string)
  prop(:selected, :boolean, default: false)

  accessibility(
    role: :tab,
    name: {:prop, :label},
    state: [selected: {:prop, :selected}, disabled: {:prop, :disabled}]
  )

  @impl LiveViewNative.UI.WidgetDef
  def structure_errors(widget, context) do
    Navigation.__blank_errors__(widget, context,
      label: "its visible text and accessible name",
      value: "what the tab sends when it is selected"
    ) ++ Navigation.__item_errors__(widget, context, ["TabBar"])
  end
end
