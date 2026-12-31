defmodule GalleryWeb.Screens.Divider do
  @moduledoc "The `Divider` screen: a line between two groups of settings, and an inset one."
  use GalleryWeb.WidgetScreen, name: :divider, title: "Divider"

  @impl GalleryWeb.WidgetScreen
  @doc "Renders texts separated by a full `Divider` and an inset decorative one."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new("Text", [id: "account"], ["Account"]),
      Widget.new("Divider", id: "section-divider"),
      Widget.new("Text", [id: "privacy"], ["Privacy"]),
      Widget.new("Divider", id: "inset-divider", inset: :start, decorative: true),
      Widget.new("Text", [id: "help"], ["Help"])
    ]
  end
end
