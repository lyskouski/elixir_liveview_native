defmodule LiveViewNative.UI.Widgets.Avatar do
  @moduledoc """
  The `"Avatar"` widget: a round picture or initials that identify a
  person or thing.

  Props:

    * `:label` (`:string`) - the name of the person or thing, which screen
      readers read instead of the picture. Required unless `:decorative`
      is `true` (`:missing_alt`), and not allowed with it
      (`:conflicting_alt`). It cannot be blank.
    * `:asset` (`:string`, optional) - a picture from the app's static
      files, as for `LiveViewNative.UI.Widgets.Image`.
    * `:url` (`:string`, optional) - an `http` or `https` picture URL, as
      for `Image`. Set at most one of `:asset` and `:url`. Other schemes,
      such as `javascript:`, `data:` and `file:`, are
      `:invalid_image_source`.
    * `:initials` (`:string`, optional) - up to 3 characters shown when
      there is no picture (`:invalid_prop_value`). Without a picture and
      initials, a person glyph is shown.
    * `:size` (`:small`, `:medium` or `:large`, default `:medium`).
    * `:decorative` (`:boolean`, default `false`) - when `true` the avatar
      is hidden from screen readers, for example next to a name that is
      already shown. An `Avatar` inside a `ListTile` must be decorative.

  Events: none. An `Avatar` has no children.

  A picture that fails to load keeps its text alternative and shows no
  initials (`docs/adr/R-032.md`).

  `LiveViewNative.UI.HTMLRenderer` renders it as:

  ```html
  <img class="lvn-avatar lvn-avatar--medium" src="/images/ada.png" alt="Ada Lovelace">
  <span class="lvn-avatar lvn-avatar--medium" role="img" aria-label="Ada Lovelace"><span class="lvn-avatar__initials" aria-hidden="true">AL</span></span>
  ```

  ## Accessibility

    * **Role and name (1.1.1, 4.1.2).** `role: :image` named by `:label`.
      The initials text and the glyph are hidden, so the name is read once.
    * **Text alternatives (1.1.1).** With `decorative: true` it is hidden.
    * **Keyboard (2.1.1).** It adds no Tab stop.
    * **Contrast (1.4.3).** Initials reach 4.5:1 on their background.
  """

  use LiveViewNative.UI.WidgetDef, type: "Avatar"

  alias LiveViewNative.UI.{Display, Navigation}

  prop(:label, :string)
  prop(:asset, :string)
  prop(:url, :string)
  prop(:initials, :string)
  prop(:size, {:one_of, [:small, :medium, :large]}, default: :medium)
  prop(:decorative, :boolean, default: false)

  accessibility(role: :image, name: {:prop, :label}, hidden: {:prop, :decorative})

  @impl LiveViewNative.UI.WidgetDef
  def structure_errors(widget, context) do
    Navigation.__blank_errors__(widget, context,
      label: "the name a screen reader reads instead of the picture",
      initials: "the text shown when there is no picture"
    ) ++
      Display.__avatar_errors__(widget, context) ++
      Display.__children_errors__(widget, context)
  end
end
