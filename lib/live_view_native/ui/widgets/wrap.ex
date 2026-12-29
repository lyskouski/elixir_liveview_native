defmodule LiveViewNative.UI.Widgets.Wrap do
  @moduledoc """
  The `"Wrap"` widget: children laid out in runs that break onto a new run
  when space runs out.

  Props:

    * `:direction` (default `:horizontal`) - `:horizontal` lays children out
      in rows, `:vertical` in columns.
    * `:spacing` (`:number`) - the gap between children in a run, in CSS
      pixels at the default text size, never negative.
    * `:run_spacing` (`:number`) - the gap between runs, in CSS pixels at
      the default text size, never negative.
    * `:alignment` (default `:start`) - one of `:start`, `:center`, `:end`,
      `:space_between`, `:space_around` and `:space_evenly`. It places the
      children along the main axis of each run.
    * `:cross_alignment` (default `:start`) - one of `:start`, `:center` and
      `:end`. It places children inside their run.

  `spacing` and `run_spacing` keep their meaning in both directions. A
  vertical `Wrap` breaks into a new column only when its height is
  bounded. `SizedBox.height` is a minimum, so it bounds the height only
  together with something else, such as a later scroll container. `Row`
  keeps its own wrapping; `Wrap` is the widget with separate run spacing,
  direction and alignment.

  Accessibility: `role: :generic`, not decorative. It exposes no role of
  its own and keeps its children exposed. Alignment only distributes space
  and never reorders children, so reading and focus order stay the tree
  order (WCAG 1.3.2, 2.4.3). Runs always wrap, so content reflows at
  320 CSS pixels (1.4.10).

  `LiveViewNative.UI.HTMLRenderer` renders it as
  `<div class="lvn-wrap lvn-wrap--<direction> lvn-wrap--align-<alignment>
  lvn-wrap--cross-<cross_alignment>">`, with `_` replaced by `-`, and
  `--lvn-spacing` and `--lvn-run-spacing` in `style` when set, each as
  `n/16` `rem`. See `docs/adr/R-021.md`.
  """

  use LiveViewNative.UI.WidgetDef, type: "Wrap"

  prop(:direction, {:one_of, [:horizontal, :vertical]}, default: :horizontal)
  prop(:spacing, :number)
  prop(:run_spacing, :number)

  prop(
    :alignment,
    {:one_of, [:start, :center, :end, :space_between, :space_around, :space_evenly]},
    default: :start
  )

  prop(:cross_alignment, {:one_of, [:start, :center, :end]}, default: :start)

  accessibility(role: :generic)
end
