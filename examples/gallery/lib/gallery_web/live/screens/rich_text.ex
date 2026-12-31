defmodule GalleryWeb.Screens.RichText do
  @moduledoc "The `RichText` screen: one sentence with bold, italic and code runs."
  use GalleryWeb.WidgetScreen, name: :rich_text, title: "RichText"

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a `RichText` holding plain text and three `Span`s."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new("RichText", [id: "sentence"], [
        "Press ",
        Widget.new("Span", [weight: :bold], ["Save"]),
        " to keep your ",
        Widget.new("Span", [italic: true], ["draft"]),
        ", or run ",
        Widget.new("Span", [monospace: true], ["mix test"]),
        " first."
      ])
    ]
  end
end
