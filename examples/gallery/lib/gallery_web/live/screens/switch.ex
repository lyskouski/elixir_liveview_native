defmodule GalleryWeb.Screens.Switch do
  @moduledoc "The `Switch` screen: a notifications setting and its state as text."
  use GalleryWeb.WidgetScreen, name: :switch, title: "Switch"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts with the setting off."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, on: false)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the `Switch` and the state."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new("Switch",
        id: "notifications",
        label: "Notifications",
        checked: assigns.on,
        events: [on_change: "notifications"]
      ),
      Widget.new("Text", [id: "notifications-state"], [
        "Notifications: #{if assigns.on, do: "on", else: "off"}"
      ])
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"notifications\"` keeps the new state."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("notifications", %Event{value: value}, screen),
    do: {:noreply, assign(screen, on: value)}
end
