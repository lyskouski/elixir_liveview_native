defmodule GalleryWeb.Screens.Radio do
  @moduledoc "The `Radio` screen: a group of three delivery options and the chosen one."
  use GalleryWeb.WidgetScreen, name: :radio, title: "Radio"

  @options [{"standard", "Standard"}, {"express", "Express"}, {"pickup", "Pick up in store"}]

  @impl GalleryWeb.WidgetScreen
  @doc "Starts with standard delivery."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, delivery: "standard")

  @impl GalleryWeb.WidgetScreen
  @doc "Renders one `Radio` per option, in the group `\"delivery\"`, and the choice."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    radios =
      for {value, label} <- @options do
        Widget.new("Radio",
          id: "delivery-#{value}",
          label: label,
          group: "delivery",
          value: value,
          checked: assigns.delivery == value,
          events: [on_change: "delivery"]
        )
      end

    {_value, label} = List.keyfind(@options, assigns.delivery, 0)
    radios ++ [Widget.new("Text", [id: "delivery"], ["Delivery: #{label}"])]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"delivery\"` keeps the chosen option; an unknown value is ignored."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("delivery", %Event{value: value}, screen) do
    if List.keymember?(@options, value, 0),
      do: {:noreply, assign(screen, delivery: value)},
      else: {:noreply, screen}
  end
end
