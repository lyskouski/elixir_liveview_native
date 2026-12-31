defmodule GalleryWeb.Screens.Spacer do
  @moduledoc "The `Spacer` screen: a label and a price pushed to the two ends of a row."
  use GalleryWeb.WidgetScreen, name: :spacer, title: "Spacer"

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a `Row` with a text, a `Spacer` and a second text."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new("Row", [id: "total-row"], [
        Widget.new("Text", [id: "total-label"], ["Total"]),
        Widget.new("Spacer", id: "total-spacer"),
        Widget.new("Text", [id: "total-value"], ["24.90 EUR"])
      ])
    ]
  end
end
