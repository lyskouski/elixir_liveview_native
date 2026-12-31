defmodule GalleryWeb.Screens.Row do
  @moduledoc "The `Row` screen: a rating shown as an icon and two texts side by side."
  use GalleryWeb.WidgetScreen, name: :row, title: "Row"

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a `Row` with an icon and two texts."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new("Text", [id: "row-intro"], ["A Row places its children side by side."]),
      Widget.new("Row", [id: "rating", spacing: :s], [
        Widget.new("Icon", name: "star", decorative: true),
        Widget.new("Text", [id: "rating-value"], ["4.8 out of 5"]),
        Widget.new("Text", [id: "rating-count"], ["(120 reviews)"])
      ])
    ]
  end
end
