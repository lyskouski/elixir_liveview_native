defmodule LiveViewNative.UI.Widgets.RichText do
  @moduledoc """
  The `"RichText"` widget: one paragraph built from runs of text.

  Its children are `LiveViewNative.UI.Widgets.Span` widgets and plain text
  nodes. Each `Span` is a run with its own weight, slant or font.

  Props:

    * `:style` (`:display`, `:headline`, `:title`, `:body`, `:label` or
      `:caption`, default `:body`) - as on `Text`.
    * `:align` (`:start`, `:center`, `:end` or `:justify`, optional) - as
      on `Text`.

  Any child that is neither a `Span` nor text is rejected by
  `LiveViewNative.UI.HTMLRenderer` with `:invalid_rich_text_child`. Links
  and other interactive runs are not supported.

  `LiveViewNative.UI.HTMLRenderer` renders it as
  `<p class="lvn-rich-text[ lvn-text--<style>][ lvn-text--align-<align>]">`,
  with the style class left out for `:body`. See `docs/adr/R-024.md`.

  ## Accessibility

    * **Role and name (1.3.1, 4.1.2).** `role: :text`. Its accessible name
      is all text in its subtree, in tree order, joined with no separator
      (`name: :text_content`), which is what a browser reads for the `<p>`.
      The HTML has no `role` or `aria-*` attribute.
    * **Information in styles (1.3.1).** Bold, italic and monospace runs
      are visual only, and every word stays in the accessible name. When
      emphasis carries meaning, say it in words too.
    * **Keyboard (2.1.1, 2.4.3).** It takes no focus and adds no tab stop.
    * **Hotkeys (2.1.4).** No `:action` prop and no events.
    * **Contrast, resize, reflow and spacing (1.4.3, 1.4.4, 1.4.10,
      1.4.12).** As for `Text`.
  """

  use LiveViewNative.UI.WidgetDef, type: "RichText"
  prop(:style, {:one_of, [:display, :headline, :title, :body, :label, :caption]}, default: :body)
  prop(:align, {:one_of, [:start, :center, :end, :justify]})
  accessibility(role: :text, name: :text_content)
end
