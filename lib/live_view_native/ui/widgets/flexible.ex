defmodule LiveViewNative.UI.Widgets.Flexible do
  @moduledoc """
  The `"Flexible"` widget: one optional child that may grow into a share
  of the free space in a `Column` or a `Row`.

  Props:

    * `:flex` (`:integer`, default `1`, at least `1`) - its share of the
      free space, against the `:flex` of the other `Spacer`, `Expanded` and
      `Flexible` siblings.
    * `:fit` (`:loose` or `:tight`, default `:loose`) - with `:loose` the
      child keeps its own size and grows only as far as its share; with
      `:tight` it fills its share, like `Expanded`.

  It must sit directly in a `Column` or a `Row`, and it holds at most one
  child.

  Accessibility: `role: :generic`. It exposes no role of its own and keeps
  its child exposed.

  `LiveViewNative.UI.HTMLRenderer` renders it as
  `<div class="lvn-flexible lvn-flexible--<fit>" style="--lvn-flex:<flex>">`.
  """

  use LiveViewNative.UI.WidgetDef, type: "Flexible"
  prop(:flex, :integer, default: 1)
  prop(:fit, {:one_of, [:loose, :tight]}, default: :loose)
  accessibility(role: :generic)
end
