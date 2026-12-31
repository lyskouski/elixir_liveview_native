defmodule GalleryWeb.Screens.SizedBox do
  @moduledoc "The `SizedBox` screen: a fixed gap between two texts."
  use GalleryWeb.WidgetScreen, name: :sized_box, title: "SizedBox"

  @impl GalleryWeb.WidgetScreen
  @doc "Renders two texts with a `SizedBox` of 48 px height between them."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new("Column", [id: "gap-column"], [
        Widget.new("Text", [id: "above"], ["Above the gap"]),
        Widget.new("SizedBox", id: "gap", height: 48),
        Widget.new("Text", [id: "below"], ["Below a gap of 48 pixels"])
      ])
    ]
  end
end
