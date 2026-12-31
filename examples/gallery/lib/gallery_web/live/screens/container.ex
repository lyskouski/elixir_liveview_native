defmodule GalleryWeb.Screens.Container do
  @moduledoc "The `Container` screen: a note in a bordered box with padding."
  use GalleryWeb.WidgetScreen, name: :container, title: "Container"

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a `Container` with padding, a border, rounded corners and the surface color."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new(
        "Container",
        [id: "note-box", padding: 16, border: 1, radius: 8, color: :surface],
        [
          Widget.new("Text", [id: "note"], [
            "This note sits in a Container with padding, a border and rounded corners."
          ])
        ]
      )
    ]
  end
end
