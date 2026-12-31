defmodule GalleryWeb.Screens.Expanded do
  @moduledoc "The `Expanded` screen: a label and a box that fills the rest of the row."
  use GalleryWeb.WidgetScreen, name: :expanded, title: "Expanded"

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a `Row` with a text and an `Expanded` bordered `Container`."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new("Row", [id: "expanded-row", spacing: :s], [
        Widget.new("Text", [id: "expanded-label"], ["To:"]),
        Widget.new("Expanded", [id: "expanded-fill"], [
          Widget.new("Container", [id: "expanded-box", padding: 8, border: 1, radius: 4], [
            Widget.new("Text", [id: "expanded-text"], ["Fills the rest of the row"])
          ])
        ])
      ])
    ]
  end
end
