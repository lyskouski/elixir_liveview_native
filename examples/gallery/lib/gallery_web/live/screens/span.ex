defmodule GalleryWeb.Screens.Span do
  @moduledoc """
  The `Span` screen: the three span styles, each inside a `RichText`, the
  only parent a `Span` can have.
  """
  use GalleryWeb.WidgetScreen, name: :span, title: "Span"

  @impl GalleryWeb.WidgetScreen
  @doc "Renders three `RichText`s, each with one bold, italic or monospace `Span`."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new("RichText", [id: "span-bold"], [
        "A ",
        Widget.new("Span", [weight: :bold], ["bold"]),
        " span."
      ]),
      Widget.new("RichText", [id: "span-italic"], [
        "An ",
        Widget.new("Span", [italic: true], ["italic"]),
        " span."
      ]),
      Widget.new("RichText", [id: "span-code"], [
        "A ",
        Widget.new("Span", [monospace: true], ["monospace"]),
        " span."
      ])
    ]
  end
end
