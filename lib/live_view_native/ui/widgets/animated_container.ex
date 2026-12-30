defmodule LiveViewNative.UI.Widgets.AnimatedContainer do
  @moduledoc """
  The `"AnimatedContainer"` widget: a `LiveViewNative.UI.Widgets.Container`
  that moves smoothly to its new size and color when the server changes
  them (`docs/adr/R-033.md`).

  Props: every prop of `Container`, with the same type and the same rules
  (`:padding`, `:padding_x`, `:padding_y`, `:margin`, `:margin_x`,
  `:margin_y`, `:width`, `:height`, `:border`, `:radius`, none negative,
  and `:color`), plus the two animation props of
  `LiveViewNative.UI.Animation`:

    * `:duration` (`:integer`, default `300`) - milliseconds, from `0` to
      `5000` (`:out_of_range` otherwise).
    * `:curve` (default `:linear`) - `:linear`, `:ease`, `:ease_in`,
      `:ease_out` or `:ease_in_out`.

  Events: none.

  It holds at most one child (`:invalid_child` otherwise); wrap several
  children in a `Column` or a `Row`.

  When the server changes a size or `:color`, the box animates from the
  old value to the new one. A change from or to an unset size or color
  does not animate; it jumps.

  `LiveViewNative.UI.HTMLRenderer` renders it like a `Container`, with two
  more classes and the duration in `style`:

  ```html
  <div class="lvn-container lvn-container--surface lvn-animated lvn-animated--ease-out" style="--lvn-padding:1rem;--lvn-animation-duration:250ms">…child…</div>
  ```

  ## Accessibility

    * **Role (1.3.1, 4.1.2).** `role: :generic`. It exposes no role, name
      or state of its own, and its child keeps its own.
    * **Keyboard (2.1.1, 2.4.3).** It adds no Tab stop and no hotkey; a
      focusable child is reached with Tab as usual.
    * **Contrast (1.4.3, 1.4.11).** `:color` uses the same color tokens as
      `Container`, so text and the focus ring keep their contrast.
    * **Reflow (1.4.4, 1.4.10).** As `Container`: it never grows wider than
      its parent, and `:height` is a minimum.
    * **Motion (2.2.2, 2.3.3).** It plays once, for at most 5000 ms, and
      not at all when the user asks for reduced motion.
  """

  use LiveViewNative.UI.WidgetDef, type: "AnimatedContainer"

  alias LiveViewNative.UI.Animation

  prop(:padding, :number)
  prop(:padding_x, :number)
  prop(:padding_y, :number)
  prop(:margin, :number)
  prop(:margin_x, :number)
  prop(:margin_y, :number)
  prop(:width, :number)
  prop(:height, :number)
  prop(:border, :number)
  prop(:radius, :number)
  prop(:color, {:one_of, [:background, :surface, :primary]})
  prop(:duration, :integer, default: Animation.default_duration())
  prop(:curve, {:one_of, Animation.curves()}, default: Animation.default_curve())

  accessibility(role: :generic)

  @impl LiveViewNative.UI.WidgetDef
  def structure_errors(widget, context) do
    Animation.__duration_errors__(widget, context.path) ++
      Animation.__child_errors__(widget, context.path, :at_most_one)
  end
end
