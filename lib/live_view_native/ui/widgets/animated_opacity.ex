defmodule LiveViewNative.UI.Widgets.AnimatedOpacity do
  @moduledoc """
  The `"AnimatedOpacity"` widget: one child that fades in or out when the
  server changes `:opacity` (`docs/adr/R-033.md`).

  Props:

    * `:opacity` (`:number`, default `1`) - from `0` (invisible) to `1`
      (fully visible), `:out_of_range` otherwise. Without
      `decorative: true` it must be `0` or `1` (`:partial_opacity`): text
      at partial opacity can fall below 4.5:1 contrast (WCAG 1.4.3), so
      values in between appear only while it animates.
    * `:decorative` (`:boolean`, default `false`) - `true` marks content
      that carries no meaning. It is hidden from assistive technology at
      any opacity and may rest at any opacity from `0` to `1`.
    * `:duration` (`:integer`, default `300`) and `:curve` (default
      `:linear`) - see `LiveViewNative.UI.Animation`.

  Events: none.

  It has exactly one child (`:invalid_child` otherwise).

  `LiveViewNative.UI.HTMLRenderer` renders it as:

  ```html
  <div class="lvn-animated-opacity lvn-animated lvn-animated--linear" style="--lvn-opacity:1;--lvn-animation-duration:300ms">…child…</div>
  ```

  and adds `aria-hidden="true" inert` when it is hidden.

  ## Accessibility

    * **Role (1.3.1, 4.1.2).** `role: :generic`. It exposes no role, name
      or state of its own, and a visible child keeps its own.
    * **Hidden content.** With `opacity: 0` or `decorative: true`, it and
      its whole subtree are hidden from assistive technology and cannot
      take focus, be clicked or be fired by a hotkey, as in Flutter, where
      `alwaysIncludeSemantics` defaults to `false`. Decorative content is
      still on screen, so it must not hold controls or meaning: a control
      in it looks enabled but does nothing.
    * **Keyboard (2.1.1, 2.4.3).** It adds no Tab stop and no hotkey.
    * **Motion (2.2.2, 2.3.1, 2.3.3).** The opacity rises or falls once,
      for at most 5000 ms, so it never flashes, and it jumps to the new
      value when the user asks for reduced motion.
  """

  use LiveViewNative.UI.WidgetDef, type: "AnimatedOpacity"

  alias LiveViewNative.UI.Animation

  prop(:opacity, :number, default: 1)
  prop(:decorative, :boolean, default: false)
  prop(:duration, :integer, default: Animation.default_duration())
  prop(:curve, {:one_of, Animation.curves()}, default: Animation.default_curve())

  accessibility(role: :generic, hidden: [{:prop, :decorative}, {:equals, :opacity, 0}])

  @impl LiveViewNative.UI.WidgetDef
  def structure_errors(widget, context) do
    Animation.__duration_errors__(widget, context.path) ++
      Animation.__opacity_errors__(widget, context.path) ++
      Animation.__child_errors__(widget, context.path, :exactly_one)
  end
end
