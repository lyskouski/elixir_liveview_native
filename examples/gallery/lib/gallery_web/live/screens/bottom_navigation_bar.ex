defmodule GalleryWeb.Screens.BottomNavigationBar do
  @moduledoc """
  The `BottomNavigationBar` screen: three main sections in the screen's
  `Scaffold` slot, after the body in reading and focus order.
  """
  use GalleryWeb.WidgetScreen, name: :bottom_navigation_bar, title: "BottomNavigationBar"

  @sections [
    {"home", "Home", "home"},
    {"search", "Search", "search"},
    {"profile", "Profile", "person"}
  ]

  @impl GalleryWeb.WidgetScreen
  @doc "Starts on Home."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, section: "home")

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the current section."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    {_value, label, _icon} = List.keyfind(@sections, assigns.section, 0)
    [Widget.new("Text", [id: "section-value"], ["Current section: #{label}"])]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "Puts the `BottomNavigationBar` into the `Scaffold`."
  @spec slots(map()) :: [Widget.t()]
  def slots(assigns) do
    items =
      for {value, label, icon} <- @sections do
        Widget.new("NavigationItem",
          id: "bottom-#{value}",
          label: label,
          value: value,
          icon: icon
        )
      end

    [
      Widget.new(
        "BottomNavigationBar",
        [
          id: "bottom-nav",
          label: "Main sections",
          selected: assigns.section,
          events: [on_select: "section"]
        ],
        items
      )
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"section\"` selects the chosen section; an unknown value is ignored."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("section", %Event{value: value}, screen) do
    if List.keymember?(@sections, value, 0),
      do: {:noreply, assign(screen, section: value)},
      else: {:noreply, screen}
  end
end
