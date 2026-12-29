defmodule LiveViewNative.UI.Widgets.Stack do
  @moduledoc """
  The `"Stack"` widget: children layered in the same area. The first child
  is at the bottom and each later child is drawn above the ones before it.

  Props:

    * `:alignment` (default `:top_start`) - one of `:top_start`,
      `:top_center`, `:top_end`, `:center_start`, `:center`, `:center_end`,
      `:bottom_start`, `:bottom_center` and `:bottom_end`. It places the
      children that are not `Positioned`. `start` and `end` follow the text
      direction, so `:top_end` is on the right in a left-to-right layout and
      on the left in a right-to-left one.

  It holds any number of children. The children that are not `Positioned`
  give the stack its size: it is at least as large as the largest of them,
  and it fills its parent's width. When every child is `Positioned` the
  stack has zero height, as in Flutter, so give it a size by wrapping it in
  a `SizedBox` or a `Container`. Use a `LiveViewNative.UI.Widgets.Positioned`
  child to place a child by offsets from the stack's edges.

  Put text in a `Text` widget: a bare string child is not layered but
  placed below the other children. The stack never clips, so a child may
  extend past its edges; the app must make sure no layer covers a control.
  There is no z-index: paint order is always tree order.

  Accessibility: `role: :generic`, not decorative. It exposes no role of
  its own and keeps its children exposed. Paint order, reading order and
  focus order are all the tree order, so an overlay (a badge, a floating
  button) is read and focused after the content it covers (WCAG 1.3.2,
  2.4.3). The child that holds keyboard focus is raised above its later
  siblings, so its focus indicator is never covered (2.4.7). The renderer
  cannot check the contrast of text drawn over an image or over another
  child; the app is responsible for that (1.4.3).

  `LiveViewNative.UI.HTMLRenderer` renders it as
  `<div class="lvn-stack lvn-stack--<alignment>">`, with `_` in the
  alignment replaced by `-` (`lvn-stack--bottom-end`). See
  `docs/adr/R-021.md`.
  """

  use LiveViewNative.UI.WidgetDef, type: "Stack"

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
    default: :top_start
  )

  accessibility(role: :generic)
end
