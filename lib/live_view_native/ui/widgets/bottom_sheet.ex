defmodule LiveViewNative.UI.Widgets.BottomSheet do
  @moduledoc """
  The `"BottomSheet"` widget: a modal panel at the bottom edge with extra
  choices, opened and closed by the server.

  Props:

    * `:title` (`:string`, required) - the visible heading and the
      accessible name of the sheet. It cannot be blank.
    * `:open` (`:boolean`, default `false`) - whether the sheet is shown.
      The server owns it: set it to `true` from any `handle_event/3` or
      `handle_info/2`, and to `false` from `:on_dismiss` and from the
      content's own buttons.
    * `:opener` (`:string`, optional) - the `id` of the button that opens
      the sheet, as for a `LiveViewNative.UI.Widgets.Dialog`.
    * `:dismissible` (`:boolean`, default `true`) - whether Escape and a
      press outside the sheet close it. The close button is always shown.
    * `:close_label` (`:string`, default `"Close"`) - the visible text and
      accessible name of the close button. It cannot be blank.

  Events:

    * `:on_dismiss` (no value) - the close button, Escape or a press
      outside the sheet (the last two only when `:dismissible`). Set
      `:open` to `false`. The HTML renderer requires it to be bound
      (`:dialog_without_on_dismiss`), because the close button is always
      there.

  Children: any content. A sheet has no result event of its own: its
  content's buttons are the results, handled by the app as usual. A
  `BottomSheet` needs an `id`, can't be inside a `Dialog` or another
  `BottomSheet` (`:nested_overlay`), and only one modal is open at a time
  (`:stacked_modal`). When `:open` is `false` nothing of it is rendered.
  See `docs/adr/R-031.md`.

  `LiveViewNative.UI.HTMLRenderer` renders an open sheet as the same
  `<dialog>` element as a `Dialog`, with the class `lvn-sheet` and no
  actions block.

  ## Accessibility

    * **Role, name and state (1.3.1, 4.1.2).** `role: :dialog`, named by
      `:title` through a heading, and modal while it is open.
    * **Keyboard and focus (2.1.1, 2.1.2, 2.4.3).** When it opens, focus
      goes to the close button. Tab stays inside. Escape dismisses it when
      `:dismissible`. When it closes, focus goes back to the opener.
    * **Pointer (2.5.1).** The close button is the single-tap alternative
      to a swipe down (gestures are R-034) and to a press outside.
  """

  use LiveViewNative.UI.WidgetDef, type: "BottomSheet"

  alias LiveViewNative.UI.{Navigation, Overlay}

  prop(:title, :string, required: true)
  prop(:open, :boolean, default: false)
  prop(:opener, :string)
  prop(:dismissible, :boolean, default: true)
  prop(:close_label, :string, default: "Close")
  event(:on_dismiss)

  accessibility(role: :dialog, name: {:prop, :title})

  @impl LiveViewNative.UI.WidgetDef
  def structure_errors(widget, context) do
    Navigation.__blank_errors__(widget, context,
      title: "the heading and accessible name of the sheet",
      close_label: "the visible text and accessible name of the close button"
    ) ++
      Navigation.__opener_errors__(widget, context) ++
      Overlay.__modal_errors__(widget, context)
  end
end
