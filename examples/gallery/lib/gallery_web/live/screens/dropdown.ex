defmodule GalleryWeb.Screens.Dropdown do
  @moduledoc "The `Dropdown` screen: a country picker and the chosen country."
  use GalleryWeb.WidgetScreen, name: :dropdown, title: "Dropdown"

  @countries [{"de", "Germany"}, {"fr", "France"}, {"pl", "Poland"}, {"es", "Spain"}]

  @impl GalleryWeb.WidgetScreen
  @doc "Starts with no country."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, country: nil)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the `Dropdown` with a placeholder and four items, and the choice."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    items =
      for {value, label} <- @countries do
        Widget.new("DropdownItem", id: "country-#{value}", label: label, value: value)
      end

    [
      Widget.new(
        "Dropdown",
        [
          id: "country",
          label: "Country",
          value: assigns.country,
          placeholder: "Choose a country",
          events: [on_change: "country"]
        ],
        items
      ),
      Widget.new("Text", [id: "country-value"], ["Country: #{label(assigns.country)}"])
    ]
  end

  defp label(value) do
    case List.keyfind(@countries, value, 0) do
      {_value, label} -> label
      nil -> "none"
    end
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"country\"` keeps the chosen value; an unknown value is ignored."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("country", %Event{value: value}, screen) do
    if List.keymember?(@countries, value, 0),
      do: {:noreply, assign(screen, country: value)},
      else: {:noreply, screen}
  end
end
