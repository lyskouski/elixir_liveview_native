defmodule GalleryWeb.Screens.Padding do
  @moduledoc "The `Padding` screen: the same text with and without padding."
  use GalleryWeb.WidgetScreen, name: :padding, title: "Padding"

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a text without padding and the same text in a `Padding` of the large step."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new("Text", [id: "plain"], ["This text has no padding."]),
      Widget.new("Padding", [id: "padded", padding: :l], [
        Widget.new("Text", [id: "padded-text"], ["This text has large padding on every side."])
      ])
    ]
  end
end
