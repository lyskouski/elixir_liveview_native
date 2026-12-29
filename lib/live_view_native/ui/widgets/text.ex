defmodule LiveViewNative.UI.Widgets.Text do
  @moduledoc """
  The `"Text"` widget: a run of text, given as its text children.

  Props:

    * `:font_size` (`:integer`, optional) - the text size in CSS pixels at
      the default text size. Renderers convert it to a unit that follows the
      user's text size.

  Accessibility: `role: :text`, and its accessible name is its text
  children (`name: :children`).

  `LiveViewNative.UI.HTMLRenderer` renders it as `<span class="lvn-text">`
  with `style="font-size:<font_size/16>rem"` when `:font_size` is set.
  """

  use LiveViewNative.UI.WidgetDef, type: "Text"
  prop(:font_size, :integer)
  accessibility(role: :text, name: :children)
end
