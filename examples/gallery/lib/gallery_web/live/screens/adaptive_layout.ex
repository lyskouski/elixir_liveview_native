defmodule GalleryWeb.Screens.AdaptiveLayout do
  @moduledoc """
  The `AdaptiveLayout` screen: the layouts of one `Adaptive`, chosen by the
  input type: a touch hint by default and a pointer hint for a mouse.
  """
  use GalleryWeb.WidgetScreen, name: :adaptive_layout, title: "AdaptiveLayout"

  @impl GalleryWeb.WidgetScreen
  @doc "Renders an `Adaptive` with a default layout and one with `input: :pointer`."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new("Adaptive", [id: "hint-layout"], [
        Widget.new("AdaptiveLayout", [id: "touch-layout"], [
          Widget.new("Text", [id: "touch-hint"], ["Default layout: tap a message to open it."])
        ]),
        Widget.new("AdaptiveLayout", [id: "pointer-layout", input: :pointer], [
          Widget.new("Text", [id: "pointer-hint"], ["Pointer layout: click a message to open it."])
        ])
      ])
    ]
  end
end
