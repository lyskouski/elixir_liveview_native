defmodule GalleryWeb.Screens.Icon do
  @moduledoc """
  The `Icon` screen: a named icon that carries meaning, and decorative
  icons next to text that already says the same.
  """
  use GalleryWeb.WidgetScreen, name: :icon, title: "Icon"

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a labelled warning `Icon` and two decorative icons beside their texts."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new("Row", [id: "warning-row", spacing: :s], [
        Widget.new("Icon", id: "warning-icon", name: "warning", label: "Warning"),
        Widget.new("Text", [id: "warning-text"], ["The battery is low."])
      ]),
      Widget.new("Row", [id: "mail-row", spacing: :s], [
        Widget.new("Icon", id: "mail-icon", name: "mail", decorative: true),
        Widget.new("Text", [id: "mail-text"], ["3 new messages"])
      ]),
      Widget.new("Row", [id: "location-row", spacing: :s], [
        Widget.new("Icon", id: "location-icon", name: "location_on", decorative: true, size: 32),
        Widget.new("Text", [id: "location-text"], ["Berlin"])
      ])
    ]
  end
end
