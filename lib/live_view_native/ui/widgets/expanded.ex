defmodule LiveViewNative.UI.Widgets.Expanded do
  @moduledoc """
  The `"Expanded"` widget: one optional child that fills a share of the
  free space in a `Column` or a `Row`.

  Props:

    * `:flex` (`:integer`, default `1`, at least `1`) - its share of the
      free space, against the `:flex` of the other `Spacer`, `Expanded` and
      `Flexible` siblings.

  It must sit directly in a `Column` or a `Row`, and it holds at most one
  child, which is stretched to fill it. In a `Row` that wraps, it grows
  within its line.

  Accessibility: `role: :generic`. It exposes no role of its own and keeps
  its child exposed.

  `LiveViewNative.UI.HTMLRenderer` renders it as
  `<div class="lvn-expanded" style="--lvn-flex:<flex>">`.
  """

  use LiveViewNative.UI.WidgetDef, type: "Expanded"
  prop(:flex, :integer, default: 1)
  accessibility(role: :generic)
end
