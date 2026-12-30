defmodule LiveViewNative.UI.Widgets.AdaptiveLayout do
  @moduledoc """
  The `"AdaptiveLayout"` widget: one layout of an `"Adaptive"`
  (`LiveViewNative.UI.Widgets.Adaptive`), with the conditions under which
  it is chosen.

  Props, both optional with no default:

    * `:min_width` (`:compact`, `:medium` or `:expanded`) - the smallest
      width class this layout is meant for. `:compact` is under 600
      logical pixels, `:medium` 600 to 839 and `:expanded` 840 and up
      (`LiveViewNative.UI.Environment.width_class/1`).
    * `:input` (`:touch` or `:pointer`) - the primary input type this
      layout is meant for.

  A layout with neither prop is the default layout of its `Adaptive`.
  There is deliberately no prop for a platform or an operating system:
  any other prop is `:unknown_prop`.

  It may be used only as a direct child of an `Adaptive`; anywhere else it
  is the render error `:not_in_adaptive`. It holds at most one child
  (`:too_many_children`); put several widgets in a `Column` or a `Row`.
  See `LiveViewNative.UI.Widgets.Adaptive` for the selection rule.

  `LiveViewNative.UI.HTMLRenderer` renders the chosen layout as
  `<div class="lvn-adaptive-layout">`. See `docs/adr/R-093.md`.

  ## Accessibility

    * **Role, name and state (1.3.1, 4.1.2).** `role: :generic`, with no
      name, value or state, and no `role`, `aria-*` or `tabindex` in HTML.
    * **Hidden layouts (1.3.1, 4.1.2).** A layout that is not chosen is
      absent from the tree and the HTML.
    * **Keyboard and focus (2.1.1, 2.4.3, 2.4.7).** It takes no focus and
      adds no tab stop. Every layout, touch layouts included, must pass
      `LiveViewNative.UI.Test.assert_accessible/1`, so keyboard users are
      served whatever the input type.
    * **Hotkeys (2.1.4).** No `:action` prop and no events.
    * **Reflow and orientation (1.4.4, 1.4.10, 1.3.4).** Conditions are
      width class and input only, never height or orientation.
  """

  use LiveViewNative.UI.WidgetDef, type: "AdaptiveLayout"
  prop(:min_width, {:one_of, [:compact, :medium, :expanded]})
  prop(:input, {:one_of, [:touch, :pointer]})
  accessibility(role: :generic)
end
