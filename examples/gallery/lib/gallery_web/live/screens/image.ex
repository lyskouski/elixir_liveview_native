defmodule GalleryWeb.Screens.Image do
  @moduledoc """
  The `Image` screen: the sample picture with a text alternative, and the
  same picture as decoration next to a caption that already describes it.
  """
  use GalleryWeb.WidgetScreen, name: :image, title: "Image"

  @impl GalleryWeb.WidgetScreen
  @doc "Renders an `Image` with `alt` text and a decorative `Image` beside a caption."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new("Image",
        id: "hill",
        asset: "images/sample.svg",
        alt: "A green hill under a yellow sun",
        width: 240
      ),
      Widget.new("Row", [id: "caption-row", spacing: :s], [
        Widget.new("Image",
          id: "hill-small",
          asset: "images/sample.svg",
          decorative: true,
          width: 48
        ),
        Widget.new("Text", [id: "caption"], ["Hill at noon"])
      ])
    ]
  end
end
