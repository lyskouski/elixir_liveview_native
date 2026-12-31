defmodule GalleryWeb.Screens.NavigationItem do
  @moduledoc """
  The `NavigationItem` screen: the same items in both of their possible
  parents, a `BottomNavigationBar` and a `Drawer`, both in the screen's
  `Scaffold` slots. One item is disabled.
  """
  use GalleryWeb.WidgetScreen, name: :navigation_item, title: "NavigationItem"

  @items [
    {"music", "Music", "star", false},
    {"podcasts", "Podcasts", "notifications", false},
    {"offline", "Offline (no downloads)", "download", true}
  ]

  @impl GalleryWeb.WidgetScreen
  @doc "Starts on Music, with the menu closed."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, item: "music", drawer_open: false)

  @impl GalleryWeb.WidgetScreen
  @doc "Adds the menu `IconButton` that opens the drawer."
  @spec actions(map()) :: [Widget.t()]
  def actions(_assigns) do
    [
      Widget.new("IconButton",
        id: "items-menu",
        icon: "menu",
        label: "Open menu",
        events: [on_press: "open_menu"]
      )
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the current item."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    {_value, label, _icon, _disabled} = List.keyfind(@items, assigns.item, 0)
    [Widget.new("Text", [id: "item-value"], ["Current item: #{label}"])]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "Puts a `Drawer` and a `BottomNavigationBar` of the same items into the `Scaffold`."
  @spec slots(map()) :: [Widget.t()]
  def slots(assigns) do
    [
      Widget.new(
        "Drawer",
        [
          id: "items-drawer",
          label: "Library menu",
          selected: assigns.item,
          open: assigns.drawer_open,
          opener: "items-menu",
          events: [on_select: "item", on_close: "close_menu"]
        ],
        items("drawer")
      ),
      Widget.new(
        "BottomNavigationBar",
        [
          id: "items-bottom",
          label: "Library",
          selected: assigns.item,
          events: [on_select: "item"]
        ],
        items("bottom")
      )
    ]
  end

  defp items(prefix) do
    for {value, label, icon, disabled} <- @items do
      Widget.new("NavigationItem",
        id: "#{prefix}-#{value}",
        label: label,
        value: value,
        icon: icon,
        disabled: disabled
      )
    end
  end

  @impl GalleryWeb.WidgetScreen
  @doc """
  `"open_menu"` opens the drawer, `"close_menu"` closes it, and `"item"`
  selects the chosen item and closes the drawer. An unknown or disabled
  value is ignored.
  """
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("open_menu", _event, screen), do: {:noreply, assign(screen, drawer_open: true)}
  def demo_event("close_menu", _event, screen), do: {:noreply, assign(screen, drawer_open: false)}

  def demo_event("item", %Event{value: value}, screen) do
    case List.keyfind(@items, value, 0) do
      {_value, _label, _icon, false} ->
        {:noreply, assign(screen, item: value, drawer_open: false)}

      _other ->
        {:noreply, screen}
    end
  end
end
