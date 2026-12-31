defmodule GalleryWeb.Screens.DatePicker do
  @moduledoc "The `DatePicker` screen: a delivery date in 2027 and the chosen date."
  use GalleryWeb.WidgetScreen, name: :date_picker, title: "DatePicker"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts with no date."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, day: "")

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the `DatePicker`, limited to 2027, and the chosen date."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new("DatePicker",
        id: "delivery-day",
        label: "Delivery day",
        value: assigns.day,
        min: "2027-01-01",
        max: "2027-12-31",
        events: [on_change: "day"]
      ),
      Widget.new("Text", [id: "delivery-day-value"], [
        "Delivery day: #{if assigns.day == "", do: "not chosen", else: assigns.day}"
      ])
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"day\"` keeps the chosen date."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("day", %Event{value: value}, screen), do: {:noreply, assign(screen, day: value)}
end
