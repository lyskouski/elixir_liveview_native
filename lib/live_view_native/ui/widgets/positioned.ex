defmodule LiveViewNative.UI.Widgets.Positioned do
  @moduledoc """
  The `"Positioned"` widget: one optional child placed by offsets from the
  edges of its `LiveViewNative.UI.Widgets.Stack`.

  Props (`:number`, in CSS pixels at the default text size, all optional,
  never negative):

    * `:top` - the distance from the top edge of the stack.
    * `:bottom` - the distance from the bottom edge of the stack.
    * `:start` - the distance from the start edge (left in a left-to-right
      layout, right in a right-to-left one).
    * `:end` - the distance from the end edge.
    * `:width` - the preferred width. It never grows wider than the stack
      (WCAG 1.4.10).
    * `:height` - the **minimum** height. The box grows with its content,
      so text is never clipped at 200% text size (WCAG 1.4.4).

  It must be a direct child of a `Stack`, and it holds at most one child.
  With no offset set, it is placed by the stack's `alignment`. When
  `start`, `end` and `width` are all set, `start` and `width` win and `end`
  is ignored. `top` and `bottom` with a `height` give a box at least
  `height` tall that spans from `top` to `bottom`.

  Accessibility: `role: :generic`, not decorative, because it holds a child
  that must stay exposed. Its place in reading and focus order is its place
  in the tree (WCAG 1.3.2, 2.4.3).

  `LiveViewNative.UI.HTMLRenderer` renders it as
  `<div class="lvn-positioned">` with `--lvn-top`, `--lvn-bottom`,
  `--lvn-start`, `--lvn-end`, `--lvn-width` and `--lvn-height` in `style`
  when set, in that order, each as `n/16` `rem`. See `docs/adr/R-021.md`.
  """

  use LiveViewNative.UI.WidgetDef, type: "Positioned"
  prop(:top, :number)
  prop(:bottom, :number)
  prop(:start, :number)
  prop(:end, :number)
  prop(:width, :number)
  prop(:height, :number)
  accessibility(role: :generic)
end
