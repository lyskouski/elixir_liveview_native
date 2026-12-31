defmodule GalleryWeb.Screens.Theme do
  @moduledoc """
  The `Theme` screen: one card forced to the dark color set inside a page
  that keeps the app theme. It shows one part of a page only; there is no
  switcher for the whole app.
  """
  use GalleryWeb.WidgetScreen, name: :theme, title: "Theme"

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a light card and a `Theme` with `brightness: :dark` around a second card."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new("Card", [id: "light-card"], [
        Widget.new("Text", [id: "light-text"], ["This card uses the app theme."])
      ]),
      Widget.new("Theme", [id: "dark-theme", brightness: :dark], [
        Widget.new("Card", [id: "dark-card"], [
          Widget.new("Text", [id: "dark-text"], ["This card uses the dark color set."])
        ])
      ])
    ]
  end
end
