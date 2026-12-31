defmodule GalleryWeb.Screens.Positioned do
  @moduledoc "The `Positioned` screen: two labels placed at opposite corners of a stack."
  use GalleryWeb.WidgetScreen, name: :positioned, title: "Positioned"

  @impl GalleryWeb.WidgetScreen
  @doc """
  Renders a `Stack` inside a 140 px high `SizedBox`, with one `Positioned`
  at the top start and one at the bottom end.
  """
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new("SizedBox", [id: "positioned-box", height: 140], [
        Widget.new("Stack", [id: "positioned-stack"], [
          Widget.new("Positioned", [id: "top-start", top: 8, start: 8], [
            Widget.new("Text", [id: "top-start-text"], ["Top start"])
          ]),
          Widget.new("Positioned", [id: "bottom-end", bottom: 8, end: 8], [
            Widget.new("Text", [id: "bottom-end-text"], ["Bottom end"])
          ])
        ])
      ])
    ]
  end
end
