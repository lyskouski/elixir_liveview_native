defmodule LiveViewNative.UI.Widgets.Icon do
  @moduledoc """
  The `"Icon"` widget: one glyph from the bundled icon set,
  `LiveViewNative.UI.Icons`.

  Props:

    * `:name` (one of `LiveViewNative.UI.Icons.names/0`, required).
    * `:label` (`:string`) - the text alternative, read instead of the
      icon.
    * `:decorative` (`:boolean`, default `false`) - `true` when the icon
      adds no information, for example next to text that says the same.
      It is then hidden from screen readers.
    * `:size` (`:integer`, default `24`, at least `1`) - the width and
      height in CSS pixels at the default text size, written as `rem`.

  An `Icon` has no children.

  `LiveViewNative.UI.HTMLRenderer` renders it as an inline
  `<svg class="lvn-icon" viewBox="0 0 24 24" focusable="false">` holding the
  icon's markup, with `role="img" aria-label="<label>"` for a labelled icon
  and `aria-hidden="true"` for a decorative one, and `:size` in
  `--lvn-icon-size` in `style`. See `docs/adr/R-024.md`.

  ## Accessibility

    * **Text alternative (1.1.1, 4.1.2).** `role: :image`, named by
      `:label`. Each instance is either named or marked decorative
      (`hidden: {:prop, :decorative}`): a missing or blank `:label` without
      `decorative: true` is `:missing_alt`, and `decorative: true` with a
      non-blank `:label` is `:conflicting_alt`. The icon files hold no
      `<title>`, so the label is the only name.
    * **Keyboard (2.1.1, 2.4.3).** It takes no focus and adds no tab stop;
      `focusable="false"` keeps older engines from adding one.
    * **Hotkeys (2.1.4).** No `:action` prop and no events.
    * **Contrast (1.4.11).** It is drawn with `currentColor`, so it has
      the contrast of the text around it.
    * **Resize (1.4.4).** Its size is in `rem`.
  """

  use LiveViewNative.UI.WidgetDef, type: "Icon"
  prop(:name, {:one_of, LiveViewNative.UI.Icons.names()}, required: true)
  prop(:label, :string)
  prop(:decorative, :boolean, default: false)
  prop(:size, :integer, default: 24)
  accessibility(role: :image, name: {:prop, :label}, hidden: {:prop, :decorative})
end
