defmodule GalleryWeb.Screens.Stack do
  @moduledoc "The `Stack` screen: a caption layered over a picture."
  use GalleryWeb.WidgetScreen, name: :stack, title: "Stack"

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a `Stack` with the sample picture and a caption on top of it."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new("Stack", [id: "photo-stack", alignment: :bottom_start], [
        Widget.new("Image",
          id: "stack-photo",
          asset: "images/sample.svg",
          alt: "A green hill under a yellow sun",
          width: 240
        ),
        Widget.new("Container", [id: "stack-caption-box", padding: 4, color: :surface], [
          Widget.new("Text", [id: "stack-caption"], ["Caption over the picture"])
        ])
      ])
    ]
  end
end
