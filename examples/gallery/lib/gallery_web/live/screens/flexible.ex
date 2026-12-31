defmodule GalleryWeb.Screens.Flexible do
  @moduledoc "The `Flexible` screen: two boxes that share a row one to two."
  use GalleryWeb.WidgetScreen, name: :flexible, title: "Flexible"

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a `Row` with two `Flexible` children of flex 1 and 2."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new("Row", [id: "flex-row", spacing: :s], [
        Widget.new("Flexible", [id: "flex-one", flex: 1, fit: :tight], [box("one", "One part")]),
        Widget.new("Flexible", [id: "flex-two", flex: 2, fit: :tight], [box("two", "Two parts")])
      ])
    ]
  end

  defp box(id, text) do
    Widget.new("Container", [id: "flex-box-#{id}", padding: 8, border: 1, radius: 4], [
      Widget.new("Text", [id: "flex-text-#{id}"], [text])
    ])
  end
end
