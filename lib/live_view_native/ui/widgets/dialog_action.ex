defmodule LiveViewNative.UI.Widgets.DialogAction do
  @moduledoc """
  The `"DialogAction"` widget: one answer button of a
  `LiveViewNative.UI.Widgets.Dialog`, for example "Cancel" or "Delete".

  Props:

    * `:label` (`:string`, required) - the visible text and the accessible
      name of the button. It cannot be blank.
    * `:value` (`:string`, required) - what the answer stands for. The
      dialog sends it with `:on_result`. Values are unique within one
      dialog, and cannot be blank.
    * `:disabled` (`:boolean`, default `false`) - when `true` the button
      cannot be focused or pressed, and its value is rejected.
    * `:action` (`:string`, optional) - the id of a
      `LiveViewNative.UI.Action` in the app's keymap. Its effective hotkey
      sends the dialog's `:on_result` with this action's `:value`.

  A `DialogAction` has no events and no children, and is valid only as a
  direct child of a `Dialog` (`:misplaced_item`), after the dialog's
  content (`:actions_not_last`). Pressing it sends the dialog's
  `:on_result`, as a `NavigationItem` sends its bar's `:on_select`. See
  `docs/adr/R-031.md`.

  `LiveViewNative.UI.HTMLRenderer` renders it inside the dialog as
  `<button class="lvn-dialog__action" type="button" value="<value>"
  phx-click="<on_result handler>" phx-value-lvn_widget="<dialog id>"
  phx-value-lvn_event="on_result">label</button>`. A disabled action has
  `disabled`, the class `lvn-dialog__action--disabled` and no `phx-*`.

  ## Accessibility

    * **Role, name and state (4.1.2).** `role: :button`, named by `:label`,
      with a `disabled` state.
    * **Keyboard (2.1.1, 2.4.7).** A native button with the shared focus
      ring. The first enabled action takes focus when the dialog opens.
    * **Hotkeys (2.1.4).** Through `:action`, shown in a hint and in
      `aria-keyshortcuts`, and remappable through the keymap.
    * **Not color alone (1.4.1).** A disabled action has a dashed border.
  """

  use LiveViewNative.UI.WidgetDef, type: "DialogAction"

  alias LiveViewNative.UI.{Navigation, Overlay}

  prop(:label, :string, required: true)
  prop(:value, :string, required: true)
  prop(:disabled, :boolean, default: false)
  prop(:action, :string)

  accessibility(role: :button, name: {:prop, :label}, state: [disabled: {:prop, :disabled}])

  @impl LiveViewNative.UI.WidgetDef
  def structure_errors(widget, context) do
    Navigation.__blank_errors__(widget, context,
      label: "its visible text and accessible name",
      value: "what the dialog sends when it is pressed"
    ) ++
      Navigation.__item_errors__(widget, context, ["Dialog"]) ++
      Overlay.__action_errors__(widget, context)
  end
end
