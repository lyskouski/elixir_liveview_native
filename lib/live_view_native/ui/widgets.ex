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

  Pass `core/0` to `LiveViewNative.UI.WidgetDef.validate_tree/2` or to a
  renderer that accepts definitions. Later widget items (R-020 to R-034)
  extend `core/0` and the renderers' mappings. See `docs/adr/R-007.md`.
  """

  alias LiveViewNative.UI.Widgets.{Button, Column, Row, Text}

  @doc """
  Returns the core widget definition modules, in a fixed order.

  ## Examples

      iex> LiveViewNative.UI.Widgets.core()
      [
        LiveViewNative.UI.Widgets.Column,
        LiveViewNative.UI.Widgets.Row,
        LiveViewNative.UI.Widgets.Text,
        LiveViewNative.UI.Widgets.Button
      ]

  """
  @spec core() :: [module()]
  def core, do: [Column, Row, Text, Button]
end
