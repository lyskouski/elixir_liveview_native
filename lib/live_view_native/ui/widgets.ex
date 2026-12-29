defmodule LiveViewNative.UI.Widgets do
  @moduledoc """
  The core widget definitions shipped with the framework.

  Each module is a `LiveViewNative.UI.WidgetDef` for one widget type:

    * `LiveViewNative.UI.Widgets.Column` (`"Column"`): children stacked
      vertically.
    * `LiveViewNative.UI.Widgets.Row` (`"Row"`): children side by side,
      wrapping when space runs out.
    * `LiveViewNative.UI.Widgets.Text` (`"Text"`): a run of text.
    * `LiveViewNative.UI.Widgets.Button` (`"Button"`): a push button whose
      visible text is its `label`.
    * `LiveViewNative.UI.Widgets.Container` (`"Container"`): one child in a
      box with padding, margin, size, border, radius and a background
      color token.
    * `LiveViewNative.UI.Widgets.Padding` (`"Padding"`): space around one
      child.
    * `LiveViewNative.UI.Widgets.Center` (`"Center"`): one child centered.
    * `LiveViewNative.UI.Widgets.Align` (`"Align"`): one child placed at
      one of nine points.
    * `LiveViewNative.UI.Widgets.SizedBox` (`"SizedBox"`): a box of a given
      size, empty or around one child.
    * `LiveViewNative.UI.Widgets.Spacer` (`"Spacer"`): empty space taking a
      share of the free space in a `Column` or `Row`.
    * `LiveViewNative.UI.Widgets.Expanded` (`"Expanded"`): one child filling
      a share of the free space in a `Column` or `Row`.
    * `LiveViewNative.UI.Widgets.Flexible` (`"Flexible"`): one child that may
      grow into a share of the free space in a `Column` or `Row`.

  Pass `core/0` to `LiveViewNative.UI.WidgetDef.validate_tree/2` or to a
  renderer that accepts definitions. Later widget items (R-021 to R-034)
  extend `core/0` and the renderers' mappings. See `docs/adr/R-007.md` and
  `docs/adr/R-020.md`.
  """

  alias LiveViewNative.UI.Widgets.{
    Align,
    Button,
    Center,
    Column,
    Container,
    Expanded,
    Flexible,
    Padding,
    Row,
    SizedBox,
    Spacer,
    Text
  }

  @doc """
  Returns the core widget definition modules, in a fixed order.

  ## Examples

      iex> LiveViewNative.UI.Widgets.core()
      [
        LiveViewNative.UI.Widgets.Column,
        LiveViewNative.UI.Widgets.Row,
        LiveViewNative.UI.Widgets.Text,
        LiveViewNative.UI.Widgets.Button,
        LiveViewNative.UI.Widgets.Container,
        LiveViewNative.UI.Widgets.Padding,
        LiveViewNative.UI.Widgets.Center,
        LiveViewNative.UI.Widgets.Align,
        LiveViewNative.UI.Widgets.SizedBox,
        LiveViewNative.UI.Widgets.Spacer,
        LiveViewNative.UI.Widgets.Expanded,
        LiveViewNative.UI.Widgets.Flexible
      ]

  """
  @spec core() :: [module()]
  def core,
    do: [
      Column,
      Row,
      Text,
      Button,
      Container,
      Padding,
      Center,
      Align,
      SizedBox,
      Spacer,
      Expanded,
      Flexible
    ]
end
