defmodule LiveViewNative.UI.Widgets.SafeArea do
  @moduledoc """
  The `"SafeArea"` widget: one optional child padded clear of the system
  insets, such as a phone's notch, status bar and home indicator.

  Props:

    * `:top`, `:right`, `:bottom`, `:left` (`:boolean`, default `true`) -
      whether that edge is padded. The edges are physical, not logical,
      because notches and system bars are physical.
    * `:minimum` (`:number`, default `0`, never negative) - the smallest
      padding of an enabled edge, in CSS pixels at the default text size.

  On each enabled edge the padding is the larger of the system inset and
  `:minimum`. On a disabled edge it is `0`. The insets are `0` in a desktop
  window, so the same screen works there unchanged. A `SafeArea` inside
  another one does not pad an edge again that the outer one already pads;
  there it pads only by its own `:minimum`.

  It holds at most one child (`:too_many_children`). A negative `:minimum`
  is `:out_of_range`.

  `LiveViewNative.UI.HTMLRenderer` renders it as
  `<div class="lvn-safe-area">`, with `lvn-safe-area--no-<edge>` for each
  disabled edge (in the order top, right, bottom, left) and
  `--lvn-safe-minimum:<minimum/16>rem` in `style` when `:minimum` is above
  `0`. On the Web the insets come from CSS `env(safe-area-inset-*)`, which
  needs `viewport-fit=cover` in the page's viewport meta.
  `LiveViewNative.UI.TestRenderer.safe_area_insets/2` gives the padding of
  each edge in tests. See `docs/adr/R-093.md`.

  ## Accessibility

    * **Role, name and state (1.3.1, 4.1.2).** `role: :generic`, with no
      name, value or state, and no `role`, `aria-*` or `tabindex` in HTML.
      Its child keeps its own role and name.
    * **Keyboard and focus (2.1.1, 2.4.3, 2.4.7).** It takes no focus, adds
      no tab stop and sets no `outline` or `overflow`, so the focus ring of
      a control inside it is never clipped.
    * **Hotkeys (2.1.4).** No `:action` prop and no events.
    * **Resize and reflow (1.4.4, 1.4.10).** `:minimum` is written in
      `rem`, so it grows with the text size, and the box has
      `max-width: 100%`.
    * **Orientation (1.3.4).** It pads whichever edges hold insets in the
      current orientation, and locks none.
  """

  use LiveViewNative.UI.WidgetDef, type: "SafeArea"
  prop(:top, :boolean, default: true)
  prop(:right, :boolean, default: true)
  prop(:bottom, :boolean, default: true)
  prop(:left, :boolean, default: true)
  prop(:minimum, :number, default: 0)
  accessibility(role: :generic)
end
