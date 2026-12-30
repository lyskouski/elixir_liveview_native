defmodule LiveViewNative.UI.Widgets.Divider do
  @moduledoc """
  The `"Divider"` widget: a thin line between sections.

  Props:

    * `:axis` (`:horizontal` or `:vertical`, default `:horizontal`) - a
      horizontal line between stacked sections, or a vertical line between
      side-by-side ones.
    * `:decorative` (`:boolean`, default `false`) - when `true` the line is
      hidden from screen readers, because it only decorates, for example
      between the rows of a list that already has structure.
    * `:inset` (`:none`, `:start` or `:both`, default `:none`) - leaves
      space at the start (as under a leading icon) or at both ends.

  Events: none. A `Divider` has no children.

  A `Divider` that is a direct child of a `ListView` becomes a list item,
  so screen readers count it ("3 of 7"). Use `decorative: true` there.
  See `docs/adr/R-032.md`.

  `LiveViewNative.UI.HTMLRenderer` renders it as:

  ```html
  <hr class="lvn-divider">
  <hr class="lvn-divider lvn-divider--vertical" aria-orientation="vertical">
  <hr class="lvn-divider" aria-hidden="true">
  ```

  ## Accessibility

    * **Role and orientation (1.3.1, 4.1.2).** `role: :separator` with its
      orientation, from a native `<hr>`.
    * **Text alternatives (1.1.1).** With `decorative: true` it is hidden.
    * **Keyboard (2.1.1).** It adds no Tab stop.
    * **Contrast (1.4.11).** The line reaches 3:1 against the page in both
      default themes.
  """

  use LiveViewNative.UI.WidgetDef, type: "Divider"

  alias LiveViewNative.UI.Display

  prop(:axis, {:one_of, [:horizontal, :vertical]}, default: :horizontal)
  prop(:decorative, :boolean, default: false)
  prop(:inset, {:one_of, [:none, :start, :both]}, default: :none)

  accessibility(role: :separator, orientation: {:prop, :axis}, hidden: {:prop, :decorative})

  @impl LiveViewNative.UI.WidgetDef
  def structure_errors(widget, context), do: Display.__children_errors__(widget, context)
end
