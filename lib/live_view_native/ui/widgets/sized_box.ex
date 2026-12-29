defmodule LiveViewNative.UI.Widgets.SizedBox do
  @moduledoc """
  The `"SizedBox"` widget: a box of a given size, empty or around one
  child. An empty one is fixed space between siblings.

  Props (`:number`, in CSS pixels at the default text size, never
  negative):

    * `:width` - the preferred width. The box never grows wider than its
      parent (WCAG 1.4.10).
    * `:height` - the **minimum** height. The box grows with its content,
      so text is never clipped at 200% text size (WCAG 1.4.4).

  It holds at most one child; wrap several children in a `Column` or a
  `Row`.

  Accessibility: `role: :generic`, not decorative, because it may hold a
  child that must stay exposed.

  `LiveViewNative.UI.HTMLRenderer` renders it as
  `<div class="lvn-sized-box">` with `--lvn-width` and `--lvn-height` in
  `style` when set, each as `n/16` `rem`.
  """

  use LiveViewNative.UI.WidgetDef, type: "SizedBox"
  prop(:width, :number)
  prop(:height, :number)
  accessibility(role: :generic)
end
