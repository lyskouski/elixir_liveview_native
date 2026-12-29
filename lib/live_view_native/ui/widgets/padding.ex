defmodule LiveViewNative.UI.Widgets.Padding do
  @moduledoc """
  The `"Padding"` widget: space around one optional child.

  Props (`:number`, in CSS pixels at the default text size, never
  negative):

    * `:padding` - the space on every side.
    * `:padding_x` / `:padding_y` - the space on the inline axis (start and
      end) and on the block axis (top and bottom). Each overrides
      `:padding` on its axis and follows the text direction.

  It holds at most one child; wrap several children in a `Column` or a
  `Row`.

  Accessibility: `role: :generic`. It exposes no role of its own and keeps
  its child exposed.

  `LiveViewNative.UI.HTMLRenderer` renders it as
  `<div class="lvn-padding">` with `--lvn-padding`, `--lvn-padding-x` and
  `--lvn-padding-y` in `style` when set, each as `n/16` `rem`.
  """

  use LiveViewNative.UI.WidgetDef, type: "Padding"
  prop(:padding, :number)
  prop(:padding_x, :number)
  prop(:padding_y, :number)
  accessibility(role: :generic)
end
