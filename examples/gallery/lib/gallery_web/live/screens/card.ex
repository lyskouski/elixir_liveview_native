defmodule GalleryWeb.Screens.Card do
  @moduledoc "The `Card` screen: a trip offer with a picture, two texts and a booking button."
  use GalleryWeb.WidgetScreen, name: :card, title: "Card"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts as not booked."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, booked: false)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a labelled `Card` with an `Image`, texts and a `Button`."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new("Card", [id: "trip", label: "Mountain trip", elevation: 2], [
        Widget.new("Image",
          id: "trip-photo",
          asset: "images/sample.svg",
          alt: "A green hill under a yellow sun",
          width: 240
        ),
        Widget.new("Text", [id: "trip-title", weight: :bold], ["Mountain trip"]),
        Widget.new("Text", [id: "trip-text"], ["Three days of walking in the hills."]),
        Widget.new("Button",
          id: "book",
          label: if(assigns.booked, do: "Booked", else: "Book the trip"),
          disabled: assigns.booked,
          events: [on_press: "book"]
        )
      ])
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"book\"` books the trip."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("book", _event, screen), do: {:noreply, assign(screen, booked: true)}
end
