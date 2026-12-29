defmodule LiveViewNative.UI.Widgets.GridView do
  @moduledoc """
  The `"GridView"` widget: keyed items laid out in columns, either a fixed
  number of columns or as many columns as fit, none wider than a maximum.

  Props:

    * `:label` (`:string`, required) - the accessible name of the grid,
      for example `"Photos"`. It must not be blank.
    * `:columns` (`:integer`, optional) - a fixed number of columns, `1` or
      more.
    * `:max_item_extent` (`:number`, optional) - the widest a column may
      be, in CSS pixels at the default text size, `1` or more. The grid
      shows as many columns as fit.
    * `:spacing` (`:number`, optional) - the gap between items in a row,
      in CSS pixels at the default text size, `0` or more.
    * `:run_spacing` (`:number`, optional) - the gap between rows, in CSS
      pixels at the default text size, `0` or more.

  Set exactly one of `:columns` and `:max_item_extent`. Setting both or
  neither is a render error. On screens of unknown width prefer
  `:max_item_extent`: it gives one column on a narrow phone and several on
  a desktop with the same template.

  A `GridView` must have an `id`, and every child is an item that must
  have an `id`. The item's `id` is carried by its list item element, not
  by the item's own root element, so the page has no duplicate `id`. Point
  a `LiveViewNative.UI.ScreenHost` focus target at a widget inside the
  item, not at the item itself.

  Rows size to their content: there is no aspect ratio and no fixed tile
  height, so text at 200% makes rows taller instead of being clipped.

  The `:max_item_extent` layout keeps every column between about half of
  `:max_item_extent` and `:max_item_extent` wide, so it can show more
  columns than Flutter's `SliverGridDelegateWithMaxCrossAxisExtent` (a
  1000 px grid with `max_item_extent: 300` gets 6 columns, where Flutter
  gives 4). When the grid is narrower than that, it shows one full-width
  column.

  Accessibility: `role: :list`, named by `:label`, not decorative. Screen
  readers announce the grid as a list with its name and item count, and
  can skip it. It is not an ARIA `grid`, because it offers no arrow-key
  navigation between items. The grid is not focusable and has no
  `:action` prop, so it adds no tab stop and no hotkey; controls inside
  the items keep their own roles, keys and hotkeys. Items are read and
  focused in tree order, row by row (WCAG 1.3.2, 2.4.3).

  `LiveViewNative.UI.HTMLRenderer` renders it as `<ul class="lvn-grid-view
  lvn-grid-view--columns" role="list" aria-label="<label>">` with
  `--lvn-columns` in `style`, or with `lvn-grid-view--extent` and
  `--lvn-max-extent` for `:max_item_extent`. `--lvn-spacing` and
  `--lvn-run-spacing` are added to `style` when set. Each item is in
  `<li class="lvn-grid-view__item">`.

  Not supported: streams, `on_select` and scrolling. Use a `ListView` for
  those, or wrap the grid in a `ScrollView`. See `docs/adr/R-023.md`.
  """

  use LiveViewNative.UI.WidgetDef, type: "GridView"

  prop(:label, :string, required: true)
  prop(:columns, :integer)
  prop(:max_item_extent, :number)
  prop(:spacing, :number)
  prop(:run_spacing, :number)

  accessibility(role: :list, name: {:prop, :label})
end
