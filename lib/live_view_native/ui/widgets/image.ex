defmodule LiveViewNative.UI.Widgets.Image do
  @moduledoc """
  The `"Image"` widget: a picture from the app's static files or from the
  network.

  Props:

    * `:asset` (`:string`) - a path relative to the app's static root, for
      example `"images/logo.png"`. The renderer adds the base, so the same
      screen works on every platform.
    * `:url` (`:string`) - an `http` or `https` URL.
    * `:alt` (`:string`) - the text alternative, read instead of the
      picture.
    * `:decorative` (`:boolean`, default `false`) - `true` when the picture
      adds no information. It is then hidden from screen readers.
    * `:fit` (`:contain`, `:cover`, `:fill`, `:none` or `:scale_down`,
      default `:contain`) - how the picture fills its box, as CSS
      `object-fit`.
    * `:width`, `:height` (`:integer`, at least `0`) - the box size in CSS
      pixels at the default text size, written as `rem`. With only `:width`
      the height follows the aspect ratio.

  Exactly one of `:asset` and `:url` must be set. `:asset` must be
  relative, without `..`, `\\`, control characters or a scheme; `:url`
  must be `http` or `https` with a host. Anything else, including
  `javascript:`, `data:` and `file:`, is `:invalid_image_source`. An `Image` has no children.

  `LiveViewNative.UI.HTMLRenderer` renders it as
  `<img class="lvn-image lvn-image--<fit>" src="<src>" alt="<alt>">`, where
  `<fit>` has `_` replaced by `-`, `src` is `"/" <> asset` or the `url`, and
  `:width` and `:height` go into `--lvn-width` and `--lvn-height` in
  `style`. A decorative image gets `alt=""`. See `docs/adr/R-024.md`.

  ## Accessibility

    * **Text alternative (1.1.1).** `role: :image`, named by `:alt`. Each
      instance is either named or marked decorative
      (`hidden: {:prop, :decorative}`): a missing or blank `:alt` without
      `decorative: true` is `:missing_alt`, and `decorative: true` with a
      non-blank `:alt` is `:conflicting_alt`. The HTML uses the native
      `alt` attribute and no ARIA.
    * **Keyboard (2.1.1, 2.4.3).** It takes no focus and adds no tab stop.
    * **Hotkeys (2.1.4).** No `:action` prop and no events.
    * **Reflow (1.4.10).** It has `max-width: 100%` and keeps its aspect
      ratio unless both sizes are given.
  """

  use LiveViewNative.UI.WidgetDef, type: "Image"
  prop(:asset, :string)
  prop(:url, :string)
  prop(:alt, :string)
  prop(:decorative, :boolean, default: false)
  prop(:fit, {:one_of, [:contain, :cover, :fill, :none, :scale_down]}, default: :contain)
  prop(:width, :integer)
  prop(:height, :integer)
  accessibility(role: :image, name: {:prop, :alt}, hidden: {:prop, :decorative})
end
