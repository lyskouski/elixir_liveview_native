defmodule LiveViewNative.UI.Widgets.Dialog do
  @moduledoc """
  The `"Dialog"` widget: a modal dialog that asks the user to confirm or
  choose something, opened and closed by the server.

  Props:

    * `:title` (`:string`, required) - the visible heading and the
      accessible name of the dialog. It cannot be blank.
    * `:open` (`:boolean`, default `false`) - whether the dialog is shown.
      The server owns it: set it to `true` from any `handle_event/3` or
      `handle_info/2`, and to `false` from `:on_result` and `:on_dismiss`.
    * `:opener` (`:string`, optional) - the `id` of the button that opens
      the dialog, a widget with role `:button` and `:on_press`
      (`:unknown_opener`). It gets the expanded state, and focus goes back
      to it when the dialog closes.
    * `:dismissible` (`:boolean`, default `true`) - whether Escape, a press
      outside the dialog and the close button can close it. With `false`
      the dialog needs an enabled `DialogAction` (`:no_way_out`), so a
      keyboard user is never trapped.
    * `:close_label` (`:string`, default `"Close"`) - the visible text and
      accessible name of the close button, shown when `:dismissible` is
      `true`. It cannot be blank.

  Events:

    * `:on_result` (`:string` value) - a `DialogAction` was pressed, or its
      hotkey used; the value is the action's `:value`.
      `LiveViewNative.UI.App` rejects a value that is not the `:value` of
      an enabled action. The HTML renderer requires it to be bound when the
      dialog has actions (`:dialog_without_on_result`).
    * `:on_dismiss` (no value) - Escape, a press outside the dialog or the
      close button, only when `:dismissible` is `true`. Set `:open` to
      `false`. The HTML renderer requires it to be bound when the dialog is
      dismissible (`:dialog_without_on_dismiss`).

  Children: content widgets first, then one or more
  `LiveViewNative.UI.Widgets.DialogAction`s with unique values
  (`:too_few_items`, `:actions_not_last`, `:duplicate_value`). A `Dialog`
  needs an `id`. It can't be inside another `Dialog` or `BottomSheet`
  (`:nested_overlay`), and only one of them is open at a time
  (`:stacked_modal`). When `:open` is `false` nothing of it is rendered.
  See `docs/adr/R-031.md`.

  `LiveViewNative.UI.HTMLRenderer` renders an open dialog as:

  ```html
  <dialog id="confirm" class="lvn-dialog" open aria-modal="true" aria-labelledby="confirm-title" data-lvn-opener="delete" data-lvn-dismissible="true" phx-hook="LvnDialog"><button class="lvn-dialog__scrim" type="button" tabindex="-1" aria-hidden="true" phx-click="close" phx-value-lvn_widget="confirm" phx-value-lvn_event="on_dismiss"></button><div class="lvn-dialog__panel"><h2 id="confirm-title" class="lvn-dialog__title">Delete file?</h2><button class="lvn-dialog__close" type="button" phx-click="close" phx-value-lvn_widget="confirm" phx-value-lvn_event="on_dismiss">Close</button><div class="lvn-dialog__content">…content…</div><div class="lvn-dialog__actions">…actions…</div></div></dialog>
  ```

  and gives the opener `aria-haspopup="dialog"`, `aria-expanded="true|false"`
  and, while the dialog is open, `aria-controls="<dialog id>"`.

  ## Accessibility

    * **Role, name and state (1.3.1, 4.1.2).** `role: :dialog`, named by
      `:title` through a heading. It is modal: while it is open, the rest of
      the page is inert and hidden from assistive technology. The opener
      tells whether it is expanded.
    * **Keyboard and focus (2.1.1, 2.1.2, 2.4.3).** When it opens, focus
      goes to the first enabled action, else the close button, else the
      dialog. Tab stays inside. Escape dismisses it when `:dismissible`.
      When it closes, focus goes back to the opener, or to the element that
      had focus before.
    * **Pointer (2.5.1).** A press outside the dialog has the close button
      as its single-tap and keyboard alternative.
    * **Hotkeys (2.1.4).** Through each action's `:action`.
    * **Not color alone (1.4.1).** The dialog has a border and a title, not
      only a dimmed background.
  """

  use LiveViewNative.UI.WidgetDef, type: "Dialog"

  alias LiveViewNative.UI.{Navigation, Overlay}

  prop(:title, :string, required: true)
  prop(:open, :boolean, default: false)
  prop(:opener, :string)
  prop(:dismissible, :boolean, default: true)
  prop(:close_label, :string, default: "Close")
  event(:on_result, value: :string)
  event(:on_dismiss)

  accessibility(role: :dialog, name: {:prop, :title})

  @impl LiveViewNative.UI.WidgetDef
  def structure_errors(widget, context) do
    Navigation.__blank_errors__(widget, context,
      title: "the heading and accessible name of the dialog",
      close_label: "the visible text and accessible name of the close button"
    ) ++
      Overlay.__dialog_errors__(widget, context) ++
      Navigation.__opener_errors__(widget, context) ++
      Overlay.__modal_errors__(widget, context)
  end
end
