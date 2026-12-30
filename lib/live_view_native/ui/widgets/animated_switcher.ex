defmodule LiveViewNative.UI.Widgets.AnimatedSwitcher do
  @moduledoc """
  The `"AnimatedSwitcher"` widget: one child that fades in when the server
  replaces it with a different one (`docs/adr/R-033.md`).

  Props: `:duration` (`:integer`, default `300`) and `:curve` (default
  `:linear`), see `LiveViewNative.UI.Animation`.

  Events: none.

  It has exactly one child (`:invalid_child` otherwise), and that child
  must be a widget with an `id` (`:missing_child_id`). The child's `id` is
  its key, as Flutter's `key`:

    * When the server gives a child with a **different** `id`, the old
      child is removed at once and the new child fades in.
    * When the `id` stays the **same**, the child is updated in place and
      nothing animates.

  The switcher itself needs an `id` too, because the renderer attaches a
  focus hook to it.

  ```heex
  <AnimatedSwitcher id="status"><Text id="saved">Saved</Text></AnimatedSwitcher>
  ```

  `LiveViewNative.UI.HTMLRenderer` renders a switcher `status` with a
  child `saved` as:

  ```html
  <div id="status" class="lvn-animated-switcher" phx-hook="LvnSwitcher" tabindex="-1" data-lvn-child="saved" style="--lvn-animation-duration:300ms"><div id="status--saved" class="lvn-animated-switcher__child lvn-animated lvn-animated--linear">…child…</div></div>
  ```

  ## Accessibility

    * **Role (1.3.1, 4.1.2).** `role: :generic`. It exposes no role, name
      or state of its own, and its child keeps its own.
    * **Keyboard and focus (2.1.1, 2.4.3).** It adds no Tab stop and no
      hotkey. When the child that held focus is replaced, focus moves at
      once to the first focusable element of the new child, or to the
      switcher when there is none. It never waits for the animation and
      never falls to the page body.
    * **Status changes (4.1.3).** A switch is **not** announced: the
      switcher adds no live region. Announce a change that matters with a
      `LiveViewNative.UI.Widgets.Snackbar`.
    * **Motion (2.2.2, 2.3.3).** The new child fades in once, for at most
      5000 ms, and appears at once when the user asks for reduced motion.
  """

  use LiveViewNative.UI.WidgetDef, type: "AnimatedSwitcher"

  alias LiveViewNative.UI.Animation

  prop(:duration, :integer, default: Animation.default_duration())
  prop(:curve, {:one_of, Animation.curves()}, default: Animation.default_curve())

  accessibility(role: :generic)

  @impl LiveViewNative.UI.WidgetDef
  def structure_errors(widget, context) do
    child_count = Animation.__child_errors__(widget, context.path, :exactly_one)

    Animation.__duration_errors__(widget, context.path) ++
      if child_count == [],
        do: Animation.__switcher_child_errors__(widget, context.path),
        else: child_count
  end
end
