defmodule GalleryWeb.Screens.Align do
  @moduledoc "The `Align` screen: a caption placed at the bottom end of a box."
  use GalleryWeb.WidgetScreen, name: :align, title: "Align"

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a bordered `Container` whose text is placed by `Align` at `:bottom_end`."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new("Container", [id: "align-box", height: 120, border: 1, radius: 8, padding: 8], [
        Widget.new("Align", [id: "align-corner", alignment: :bottom_end], [
          Widget.new("Text", [id: "align-text"], ["Placed at the bottom end"])
        ])
      ])
    ]
  end
end
