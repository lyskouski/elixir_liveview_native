defmodule GalleryWeb.Screens.Avatar do
  @moduledoc """
  The `Avatar` screen: initials, a picture and a decorative avatar next to
  a visible name. Every avatar is named or decorative.
  """
  use GalleryWeb.WidgetScreen, name: :avatar, title: "Avatar"

  @impl GalleryWeb.WidgetScreen
  @doc "Renders three `Avatar`s in three sizes."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new("Row", [id: "avatars", spacing: :m], [
        Widget.new("Avatar", id: "ada", label: "Ada Lovelace", initials: "AL", size: :small),
        Widget.new("Avatar", id: "hill-avatar", label: "Hill club", asset: "images/sample.svg"),
        Widget.new("Avatar", id: "grace", decorative: true, size: :large)
      ]),
      Widget.new("Text", [id: "grace-name"], ["The large avatar belongs to Grace Hopper."])
    ]
  end
end
