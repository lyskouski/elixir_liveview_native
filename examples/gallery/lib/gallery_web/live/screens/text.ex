defmodule GalleryWeb.Screens.Text do
  @moduledoc "The `Text` screen: plain, bold, italic and centered text."
  use GalleryWeb.WidgetScreen, name: :text, title: "Text"

  @impl GalleryWeb.WidgetScreen
  @doc "Renders four `Text`s with different weights, slant and alignment."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new("Text", [id: "text-plain"], ["Plain text in the body size."]),
      Widget.new("Text", [id: "text-bold", weight: :bold], ["Bold text for emphasis."]),
      Widget.new("Text", [id: "text-italic", italic: true], ["Italic text for a quote."]),
      Widget.new("Text", [id: "text-center", align: :center], ["Centered text."])
    ]
  end
end
