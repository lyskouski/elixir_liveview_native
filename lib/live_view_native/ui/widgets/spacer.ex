defmodule LiveViewNative.UI.Widgets.Spacer do
  @moduledoc """
  The `"Spacer"` widget: empty space that takes a share of the free space
  in a `Column` or a `Row`.

  Props:

    * `:flex` (`:integer`, default `1`, at least `1`) - its share of the
      free space, against the `:flex` of the other `Spacer`, `Expanded` and
      `Flexible` siblings.

  It must sit directly in a `Column` or a `Row`, and it never has
  children.

  Accessibility: `:decorative`. It is hidden from screen readers. Because
  it cannot have children, it can never hide content (WCAG 1.1.1).

  `LiveViewNative.UI.HTMLRenderer` renders it as
  `<div class="lvn-spacer" aria-hidden="true" style="--lvn-flex:<flex>"></div>`.
  """

  use LiveViewNative.UI.WidgetDef, type: "Spacer"
  prop(:flex, :integer, default: 1)
  accessibility(:decorative)
end
