defmodule LiveViewNative.UI.Widgets.Container do
  @moduledoc """
  The `"Container"` widget: one optional child in a box with padding,
  margin, size, a border, rounded corners and a background color.

  Props (all sizes are `:number`, in CSS pixels at the default text size;
  renderers convert them to a unit that follows the user's text size, and
  none may be negative):

    * `:padding` - the space inside the box, on every side.
    * `:padding_x` / `:padding_y` - the padding on the inline axis (start
      and end) and on the block axis (top and bottom). Each overrides
      `:padding` on its axis. They follow the text direction, so
      right-to-left layouts need no extra code.
    * `:margin`, `:margin_x`, `:margin_y` - the space outside the box, the
      same way.
    * `:width` - the preferred width. The box never grows wider than its
      parent, so content reflows on narrow screens (WCAG 1.4.10).
    * `:height` - the **minimum** height. The box grows with its content,
      so text is never clipped at 200% text size (WCAG 1.4.4). This differs
      from Flutter, where the height is exact (`docs/adr/R-020.md`).
    * `:border` - the border width, drawn in the `border` color token.
    * `:radius` - the corner radius.
    * `:color` (`:background`, `:surface` or `:primary`, optional) - the
      background color token. Each also sets the text color and the focus
      ring color of everything inside, so text keeps at least 4.5:1 and the
      focus ring at least 3:1 (WCAG 1.4.3, 1.4.11). A filled `Button`
      inside a `:primary` container has the same fill as the box; use
      `variant: :outlined` there.

  It holds at most one child; wrap several children in a `Column` or a
  `Row`.

  Accessibility: `role: :generic`. It exposes no role of its own and keeps
  its child exposed. `:color` changes only how the box looks and never
  carries meaning by itself (WCAG 1.4.1).

  `LiveViewNative.UI.HTMLRenderer` renders it as
  `<div class="lvn-container">`, adds `lvn-container--<color>` when
  `:color` is set, and writes every set size as a custom property in
  `style`, for example `style="--lvn-padding:1rem;--lvn-width:20rem"`.
  """

  use LiveViewNative.UI.WidgetDef, type: "Container"
  prop(:padding, :number)
  prop(:padding_x, :number)
  prop(:padding_y, :number)
  prop(:margin, :number)
  prop(:margin_x, :number)
  prop(:margin_y, :number)
  prop(:width, :number)
  prop(:height, :number)
  prop(:border, :number)
  prop(:radius, :number)
  prop(:color, {:one_of, [:background, :surface, :primary]})
  accessibility(role: :generic)
end
