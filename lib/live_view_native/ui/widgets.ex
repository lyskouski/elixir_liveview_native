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
    * `LiveViewNative.UI.Widgets.Stack` (`"Stack"`): children layered in
      the same area, the first at the bottom.
    * `LiveViewNative.UI.Widgets.Positioned` (`"Positioned"`): one child
      placed by offsets from the edges of its `Stack`.
    * `LiveViewNative.UI.Widgets.Wrap` (`"Wrap"`): children in runs that
      break onto a new run when space runs out.
    * `LiveViewNative.UI.Widgets.ScrollView` (`"ScrollView"`): a bounded,
      keyboard-reachable area whose children scroll.
    * `LiveViewNative.UI.Widgets.ListView` (`"ListView"`): a list of keyed
      items, given as children or built from a LiveView stream.
    * `LiveViewNative.UI.Widgets.GridView` (`"GridView"`): keyed items in a
      fixed number of columns or in as many columns as fit.
    * `LiveViewNative.UI.Widgets.Adaptive` (`"Adaptive"`): several layouts
      of the same content, of which the one chosen for the screen's width
      class and input type is shown.
    * `LiveViewNative.UI.Widgets.AdaptiveLayout` (`"AdaptiveLayout"`): one
      layout of an `Adaptive`, with its conditions.
    * `LiveViewNative.UI.Widgets.SafeArea` (`"SafeArea"`): one child padded
      clear of the notch and system bars.

  Pass `core/0` to `LiveViewNative.UI.WidgetDef.validate_tree/2` or to a
  renderer that accepts definitions. Later widget items (R-024 to R-034)
  extend `core/0` and the renderers' mappings. See `docs/adr/R-007.md`,
  `docs/adr/R-020.md`, `docs/adr/R-021.md`, `docs/adr/R-022.md`,
  `docs/adr/R-023.md` and `docs/adr/R-093.md`.
  """

  alias LiveViewNative.UI.Widgets.{
    Adaptive,
    AdaptiveLayout,
    Align,
    Button,
    Center,
    Column,
    Container,
    Expanded,
    Flexible,
    GridView,
    ListView,
    Padding,
    Positioned,
    Row,
    SafeArea,
    ScrollView,
    SizedBox,
    Spacer,
    Stack,
    Text,
    Wrap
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
        LiveViewNative.UI.Widgets.Flexible,
        LiveViewNative.UI.Widgets.Stack,
        LiveViewNative.UI.Widgets.Positioned,
        LiveViewNative.UI.Widgets.Wrap,
        LiveViewNative.UI.Widgets.ScrollView,
        LiveViewNative.UI.Widgets.ListView,
        LiveViewNative.UI.Widgets.GridView,
        LiveViewNative.UI.Widgets.Adaptive,
        LiveViewNative.UI.Widgets.AdaptiveLayout,
        LiveViewNative.UI.Widgets.SafeArea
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
      Flexible,
      Stack,
      Positioned,
      Wrap,
      ScrollView,
      ListView,
      GridView,
      Adaptive,
      AdaptiveLayout,
      SafeArea
    ]
end
