defmodule LiveViewNative.UI.Widgets.Column do
  @moduledoc """
  The `"Column"` widget: its children stacked vertically, in order.

  Props:

    * `:spacing` (`:integer`, optional) - the gap between children, in CSS
      pixels at the default text size. Renderers convert it to a unit that
      follows the user's text size.

  Accessibility: `role: :generic`. It exposes no role of its own and keeps
  its children exposed.

  `LiveViewNative.UI.HTMLRenderer` renders it as `<div class="lvn-column">`
  with `style="--lvn-spacing:<spacing/16>rem"` when `:spacing` is set.
  """

  use LiveViewNative.UI.WidgetDef, type: "Column"
  prop(:spacing, :integer)
  accessibility(role: :generic)
end
