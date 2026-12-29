defmodule LiveViewNative.UI.Widgets.Center do
  @moduledoc """
  The `"Center"` widget: one optional child centered in the available
  space, on both axes.

  Props: none. It is the same as `LiveViewNative.UI.Widgets.Align` with
  `alignment: :center`.

  It holds at most one child; wrap several children in a `Column` or a
  `Row`.

  Accessibility: `role: :generic`. It exposes no role of its own and keeps
  its child exposed. Centering moves the child visually only; reading and
  focus order stay the tree order.

  `LiveViewNative.UI.HTMLRenderer` renders it as
  `<div class="lvn-align lvn-align--center">`.
  """

  use LiveViewNative.UI.WidgetDef, type: "Center"
  accessibility(role: :generic)
end
