defmodule LiveViewNative.UI.Widgets.Align do
  @moduledoc """
  The `"Align"` widget: one optional child placed at a point of the
  available space.

  Props:

    * `:alignment` (default `:center`) - one of `:top_start`,
      `:top_center`, `:top_end`, `:center_start`, `:center`, `:center_end`,
      `:bottom_start`, `:bottom_center` and `:bottom_end`. `start` and `end`
      follow the text direction, so `:center_start` is on the left in a
      left-to-right layout and on the right in a right-to-left one.

  It holds at most one child; wrap several children in a `Column` or a
  `Row`.

  Accessibility: `role: :generic`. It exposes no role of its own and keeps
  its child exposed. Alignment moves the child visually only; reading and
  focus order stay the tree order (WCAG 1.3.2, 2.4.3).

  `LiveViewNative.UI.HTMLRenderer` renders it as
  `<div class="lvn-align lvn-align--<alignment>">`, with `_` in the
  alignment replaced by `-` (`lvn-align--bottom-end`).
  """

  use LiveViewNative.UI.WidgetDef, type: "Align"

  prop(
    :alignment,
    {:one_of,
     [
       :top_start,
       :top_center,
       :top_end,
       :center_start,
       :center,
       :center_end,
       :bottom_start,
       :bottom_center,
       :bottom_end
     ]},
    default: :center
  )

  accessibility(role: :generic)
end
