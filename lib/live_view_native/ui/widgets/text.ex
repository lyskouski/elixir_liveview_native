defmodule LiveViewNative.UI.Widgets.Text do
  @moduledoc """
  The `"Text"` widget: a run of text, given as its text children.

  Props:

    * `:font_size` (`:integer`, optional) - the text size in CSS pixels at
      the default text size. Renderers convert it to a unit that follows the
      user's text size. When set, it overrides the size that `:style` gives;
      the line height still comes from `:style`.
    * `:style` (`:display`, `:headline`, `:title`, `:body`, `:label` or
      `:caption`, default `:body`) - a named size and line height from a
      fixed type scale.
    * `:weight` (`:regular`, `:medium` or `:bold`, default `:regular`).
    * `:italic` (`:boolean`, default `false`).
    * `:align` (`:start`, `:center`, `:end` or `:justify`, optional) - the
      horizontal alignment. `:start` and `:end` are logical directions, so
      they mirror in right-to-left text. Avoid `:justify` for long text.

  `style: :headline` (and `:display` and `:title`) changes only the look.
  The text is still read as plain text, not as a heading.

  `LiveViewNative.UI.HTMLRenderer` renders it as
  `<span class="lvn-text[ lvn-text--<style>][ lvn-text--<weight>][ lvn-text--italic][ lvn-text--align-<align>]">`,
  with `style="font-size:<font_size/16>rem"` when `:font_size` is set. The
  style class is left out for `:body`, the weight class for `:regular`. See
  `docs/adr/R-024.md`.

  ## Accessibility

    * **Role and name (1.3.1, 4.1.2).** `role: :text`, and its accessible
      name is its text children (`name: :children`). The HTML has no
      `role` or `aria-*` attribute, so screen readers read the text in place.
    * **Information in styles (1.3.1).** Weight and italic are visual only.
      When emphasis carries meaning, say it in words too.
    * **Keyboard (2.1.1, 2.4.3).** It takes no focus and adds no tab stop.
    * **Hotkeys (2.1.4).** No `:action` prop and no events.
    * **Contrast (1.4.3).** Its color is `--lvn-color-text`, with no
      opacity, at least 4.5:1 for every style.
    * **Resize, reflow and spacing (1.4.4, 1.4.10, 1.4.12).** Sizes are in
      `rem`, line heights are unitless, long words wrap, and the text is
      never clipped or truncated.
  """

  use LiveViewNative.UI.WidgetDef, type: "Text"
  prop(:font_size, :integer)
  prop(:style, {:one_of, [:display, :headline, :title, :body, :label, :caption]}, default: :body)
  prop(:weight, {:one_of, [:regular, :medium, :bold]}, default: :regular)
  prop(:italic, :boolean, default: false)
  prop(:align, {:one_of, [:start, :center, :end, :justify]})
  accessibility(role: :text, name: :children)
end
