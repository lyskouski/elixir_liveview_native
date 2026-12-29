defmodule LiveViewNative.UI.Widgets.ScrollView do
  @moduledoc """
  The `"ScrollView"` widget: a bounded area whose children scroll when
  they do not fit.

  Props:

    * `:label` (`:string`, required) - the accessible name of the scroll
      area, for example `"Notes"`. It must not be blank.
    * `:direction` (default `:vertical`) - `:vertical` stacks the children
      like a `Column` and scrolls up and down; `:horizontal` lays them out
      in one row that does not wrap and scrolls sideways.
    * `:height` (`:number`, optional) - the maximum block size in CSS
      pixels at the default text size, `0` or more. Without it the area
      grows with its content and scrolls only when its parent bounds it.

  No events.

  Children are laid out like a `Column` (vertical) or a non-wrapping row
  (horizontal). `Spacer`, `Expanded` and `Flexible` can't be direct
  children (`:not_in_flex_parent`). A vertical `Wrap` inside it still
  doesn't wrap into columns, because the `Wrap` itself is not
  height-bounded.

  Accessibility: `role: :group`, named by `:label`, not decorative. It is
  always a tab stop, so keyboard users can reach it and scroll it with the
  arrow keys, Page Up, Page Down, Home and End (WCAG 2.1.1). It uses
  `:group` and not a landmark `:region`, so many scroll areas on one page
  don't flood the landmark list. Its children keep their tree order, which
  is reading and focus order (1.3.2, 2.4.3).

  `LiveViewNative.UI.HTMLRenderer` renders it as
  `<div class="lvn-scroll-view lvn-scroll-view--<direction>" role="group"
  aria-label="<label>" tabindex="0">`, with `--lvn-height` in `style` when
  `:height` is set, as `n/16` `rem`. See `docs/adr/R-022.md`.
  """

  use LiveViewNative.UI.WidgetDef, type: "ScrollView"

  prop(:label, :string, required: true)
  prop(:direction, {:one_of, [:vertical, :horizontal]}, default: :vertical)
  prop(:height, :number)

  accessibility(role: :group, name: {:prop, :label})
end
