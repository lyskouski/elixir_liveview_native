defmodule LiveViewNative.UI.Widgets.Row do
  @moduledoc """
  The `"Row"` widget: its children side by side, in order, wrapping onto the
  next line when there is not enough room.

  Props:

    * `:spacing` (`:integer` or a spacing token, optional) - the gap between
      children. An integer is in CSS pixels at the default text size;
      renderers convert it to a unit that follows the user's text size. A
      token `:xs`, `:s`, `:m`, `:l` or `:xl` uses that step of the
      `LiveViewNative.UI.Theme` spacing scale in effect, so the gap follows
      the app theme and any enclosing `"Theme"` widget.

  Accessibility: `role: :generic`. It exposes no role of its own and keeps
  its children exposed.

  `LiveViewNative.UI.HTMLRenderer` renders it as `<div class="lvn-row">`
  with `style="--lvn-spacing:<spacing/16>rem"` when `:spacing` is an
  integer, and `style="--lvn-spacing:var(--lvn-space-<token>)"` when it is a
  token.
  """

  use LiveViewNative.UI.WidgetDef, type: "Row"
  prop(:spacing, {:or, [:integer, {:one_of, [:xs, :s, :m, :l, :xl]}]})
  accessibility(role: :generic)
end
