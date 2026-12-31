defmodule GalleryWeb.Screens.TabBar do
  @moduledoc "The `TabBar` screen: three sections of a product page and the panel they control."
  use GalleryWeb.WidgetScreen, name: :tab_bar, title: "TabBar"

  @tabs [
    {"overview", "Overview", "A light tent for two people."},
    {"specs", "Specs", "Weight: 1.2 kg. Packed size: 40 by 15 cm."},
    {"reviews", "Reviews", "4.8 out of 5 from 120 reviews."}
  ]

  @impl GalleryWeb.WidgetScreen
  @doc "Starts on the overview."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, tab: "overview")

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the `TabBar` and the panel of the selected tab."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    tabs =
      for {value, label, _text} <- @tabs,
          do: Widget.new("Tab", id: "tab-#{value}", label: label, value: value)

    {_value, label, text} = List.keyfind(@tabs, assigns.tab, 0)

    [
      Widget.new(
        "TabBar",
        [
          id: "product-tabs",
          label: "Product sections",
          selected: assigns.tab,
          panel: "tab-panel",
          events: [on_select: "tab"]
        ],
        tabs
      ),
      Widget.new("Column", [id: "tab-panel", spacing: :s], [
        Widget.new("Text", [id: "tab-showing"], ["Showing: #{label}"]),
        Widget.new("Text", [id: "tab-text"], [text])
      ])
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"tab\"` selects the chosen tab; an unknown value is ignored."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("tab", %Event{value: value}, screen) do
    if List.keymember?(@tabs, value, 0),
      do: {:noreply, assign(screen, tab: value)},
      else: {:noreply, screen}
  end
end
