defmodule LiveViewNative.UI.Widgets.Span do
  @moduledoc """
  The `"Span"` widget: one run of text inside a
  `LiveViewNative.UI.Widgets.RichText`.

  Its children are text only. It must be a direct child of a `RichText`.

  Props:

    * `:weight` (`:regular`, `:medium` or `:bold`, default `:regular`).
    * `:italic` (`:boolean`, default `false`).
    * `:monospace` (`:boolean`, default `false`) - a fixed-width font.

  `LiveViewNative.UI.HTMLRenderer` rejects a `Span` outside a `RichText`
  (`:not_in_rich_text`) and a `Span` with a widget child
  (`:children_not_allowed`). It renders it as
  `<span class="lvn-span[ lvn-text--<weight>][ lvn-text--italic][ lvn-span--monospace]">`,
  with the weight class left out for `:regular`. See `docs/adr/R-024.md`.

  ## Accessibility

    * **Role (1.3.1, 4.1.2).** `role: :generic`, with no name, value or
      state, so its text is read as part of the paragraph. The HTML has no
      `role` or `aria-*` attribute.
    * **Not color alone (1.4.1).** Weight, italic and monospace change the
      shape of the glyphs; no prop changes color.
    * **Keyboard (2.1.1, 2.4.3).** It takes no focus and adds no tab stop.
    * **Hotkeys (2.1.4).** No `:action` prop and no events.
    * **Contrast (1.4.3).** It has no color rule and inherits the
      paragraph's color.
  """

  use LiveViewNative.UI.WidgetDef, type: "Span"
  prop(:weight, {:one_of, [:regular, :medium, :bold]}, default: :regular)
  prop(:italic, :boolean, default: false)
  prop(:monospace, :boolean, default: false)
  accessibility(role: :generic)
end
