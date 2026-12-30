defmodule LiveViewNative.UI.Widgets.Theme do
  @moduledoc """
  The `"Theme"` widget: overrides some `LiveViewNative.UI.Theme` tokens, or
  the brightness, for its one optional child and everything inside it. It
  plays the part of Flutter's `Theme` widget.

  Props:

    * `:overrides` (`:map`, default `%{}`) - partial tokens, in the shape
      `LiveViewNative.UI.Theme.new/1` accepts, for example
      `%{colors: %{light: %{primary: "#00507a"}}, spacing: %{m: 20}}`.
      `brightness` is not allowed here; use the `:brightness` prop. A
      `:map` prop cannot be set from a `~LVN` template attribute, so build
      the widget with `LiveViewNative.UI.Widget.new/3`.
    * `:brightness` (`:inherit`, `:light` or `:dark`, default `:inherit`) -
      `:inherit` keeps the brightness in effect around the widget; `:light`
      and `:dark` force that color set for the subtree.

  The subtree inherits every token it does not override from the nearest
  enclosing `"Theme"` widget, or from the app theme (the `:lvn_theme`
  assign of `LiveViewNative.UI.App`) at the root.

  The merged theme must meet the contrast pairs of
  `LiveViewNative.UI.Theme` in both variants, also when the failing token
  comes from an ancestor. Otherwise the tree is not rendered: a malformed
  override is `:invalid_theme_override`, a failing pair is
  `:insufficient_contrast`, and more than one child is
  `:too_many_children`.

  `LiveViewNative.UI.HTMLRenderer` renders it as
  `<div class="lvn-theme" style="..." data-lvn-brightness="light|dark">`,
  where `style` holds only the overridden tokens as CSS custom properties
  and `data-lvn-brightness` is the effective brightness when it is not
  `:system`. See `docs/adr/R-029.md`.

  ## Accessibility

    * **Role, name, value and state (1.3.1, 4.1.2).** `role: :generic`.
      The wrapper has no `role`, `aria-*` or `tabindex`, so assistive
      technology reads the child exactly as without it.
    * **Keyboard and focus (2.1.1, 2.1.2, 2.4.3).** No tab stop and no key
      handler; the child's tab order is unchanged. Changing a theme only
      patches attributes, so focus stays where it is.
    * **Focus visible and contrast (1.4.3, 1.4.11, 2.4.7).** Every theme
      that can render keeps text at 4.5:1 and borders and focus rings at
      3:1 in both variants.
    * **Use of color (1.4.1).** Themes change color values only; state
      signals such as dashed disabled borders and error text stay.
    * **Resize and reflow (1.4.4, 1.4.10).** Type sizes and spacing are
      emitted in `rem`, line heights without a unit, and the wrapper sets
      no width, height or overflow.
    * **Hotkeys (2.1.4).** Not applicable: it declares no event and no
      action. A brightness switch is an app's own `Switch` or `Button`.
  """

  use LiveViewNative.UI.WidgetDef, type: "Theme"
  prop(:overrides, :map, default: %{})
  prop(:brightness, {:one_of, [:inherit, :light, :dark]}, default: :inherit)
  accessibility(role: :generic)
end
