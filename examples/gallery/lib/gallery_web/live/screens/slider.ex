defmodule GalleryWeb.Screens.Slider do
  @moduledoc "The `Slider` screen: a volume control and its value as text."
  use GalleryWeb.WidgetScreen, name: :slider, title: "Slider"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts at a volume of 40."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, volume: 40)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the `Slider` in steps of 10 and the volume."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new("Slider",
        id: "volume",
        label: "Volume",
        value: assigns.volume,
        step: 10,
        value_text: "#{assigns.volume} %",
        events: [on_change: "volume"]
      ),
      Widget.new("Text", [id: "volume-value"], ["Volume: #{assigns.volume}"])
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"volume\"` keeps the new value."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("volume", %Event{value: value}, screen),
    do: {:noreply, assign(screen, volume: value)}
end
