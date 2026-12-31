defmodule GalleryWeb.Screens.SafeArea do
  @moduledoc "The `SafeArea` screen: content padded clear of notches and rounded corners."
  use GalleryWeb.WidgetScreen, name: :safe_area, title: "SafeArea"

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a `SafeArea` with a minimum padding of 8 px around a text."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new("SafeArea", [id: "safe", minimum: 8], [
        Widget.new("Text", [id: "safe-text"], [
          "This text keeps clear of notches, rounded corners and system bars."
        ])
      ])
    ]
  end
end
