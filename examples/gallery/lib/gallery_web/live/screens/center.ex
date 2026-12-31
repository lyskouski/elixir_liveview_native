defmodule GalleryWeb.Screens.Center do
  @moduledoc "The `Center` screen: an empty-state message centered in a box."
  use GalleryWeb.WidgetScreen, name: :center, title: "Center"

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a bordered `Container` whose text is placed by a `Center`."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new("Container", [id: "empty-box", height: 120, border: 1, radius: 8], [
        Widget.new("Center", [id: "empty-center"], [
          Widget.new("Text", [id: "empty"], ["No messages yet"])
        ])
      ])
    ]
  end
end
