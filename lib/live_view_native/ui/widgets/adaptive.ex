defmodule LiveViewNative.UI.Widgets.Adaptive do
  @moduledoc """
  The `"Adaptive"` widget: several layouts of the same content, of which
  the framework shows exactly one, chosen by the width class and the input
  type of the screen. A screen never asks which platform it runs on.

  It has no props. It must have an `id`, and every child must be an
  `"AdaptiveLayout"` (`LiveViewNative.UI.Widgets.AdaptiveLayout`):

    * exactly one child has neither `min_width` nor `input`. It is the
      **default layout**, used when no other layout matches;
    * no two children have the same `{min_width, input}`.

  Breaking a rule is a render error at the `Adaptive`'s path
  (`:missing_id`, `:invalid_adaptive_child`, `:missing_default_layout`,
  `:multiple_default_layouts`, `:duplicate_layout_conditions`), reported
  for every `Adaptive` in the tree, whatever the screen size.

  ## Selection rule

  `LiveViewNative.UI.Adaptive.resolve/2` reads a
  `LiveViewNative.UI.Environment`. A layout matches when its `min_width`
  is absent or at or below the environment's width class
  (`:compact < :medium < :expanded`), and its `input` is absent or equal to
  the environment's input. Among the matching layouts the highest
  `min_width` wins; on a tie, a layout with `input` set beats one without.
  The default always matches, so exactly one layout is chosen. Only width
  and input count, never height or orientation.

  Widget ids may repeat across the layouts of one `Adaptive`, because only
  one layout is ever rendered. Use the same `id` (and the same `action`)
  for the same control in every layout, so focus and hotkeys follow it.

  `LiveViewNative.UI.HTMLRenderer` renders it as
  `<div id="<id>" class="lvn-adaptive" data-lvn-width="<class>"
  data-lvn-input="<input>">` around the chosen layout only. See
  `docs/adr/R-093.md`.

  ## Accessibility

    * **Role, name and state (1.3.1, 4.1.2).** `role: :generic`, with no
      name, value or state. It adds no `role`, `aria-*` or `tabindex`, so
      screen readers read straight through it.
    * **Hidden layouts (1.3.1, 4.1.2).** Layouts that are not chosen are
      removed from the tree before rendering, not hidden with CSS, so no
      screen reader reaches them and no hidden control can take focus.
    * **Keyboard and focus (2.1.1, 2.4.3, 2.4.7).** It takes no focus, adds
      no tab stop and sets no `outline`. The focus order of a layout is its
      tree order. After a layout switch the `LvnEnvironment` hook puts
      focus back on the element with the same `id`, or on the first
      focusable element of the same `Adaptive`.
    * **Hotkeys (2.1.4).** It has no `:action` prop and binds no event, so
      it adds no hotkey. A `Button` may carry the same `action` in every
      layout.
    * **Reflow, resize and orientation (1.4.4, 1.4.10, 1.3.4).** Browser
      zoom narrows the width in CSS pixels, so zooming moves the user to a
      narrower layout. 320 CSS pixels is `:compact`. Height and orientation
      are never read.
  """

  use LiveViewNative.UI.WidgetDef, type: "Adaptive"
  accessibility(role: :generic)
end
