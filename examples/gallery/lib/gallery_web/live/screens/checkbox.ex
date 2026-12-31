defmodule GalleryWeb.Screens.Checkbox do
  @moduledoc "The `Checkbox` screen: a newsletter option and its state as text."
  use GalleryWeb.WidgetScreen, name: :checkbox, title: "Checkbox"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts unsubscribed."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, subscribed: false)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the `Checkbox` and the state."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new("Checkbox",
        id: "subscribe",
        label: "Send me the monthly newsletter",
        checked: assigns.subscribed,
        events: [on_change: "subscribe"]
      ),
      Widget.new("Text", [id: "subscribed"], [
        "Subscribed: #{if assigns.subscribed, do: "yes", else: "no"}"
      ])
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"subscribe\"` keeps the new state."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("subscribe", %Event{value: value}, screen),
    do: {:noreply, assign(screen, subscribed: value)}
end
