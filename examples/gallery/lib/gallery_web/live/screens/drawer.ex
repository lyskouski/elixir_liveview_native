defmodule GalleryWeb.Screens.Drawer do
  @moduledoc """
  The `Drawer` screen: a side menu in the screen's `Scaffold` slot, opened
  by a menu button in the `AppBar`. Choosing a page or closing the menu
  returns focus to the menu button.
  """
  use GalleryWeb.WidgetScreen, name: :drawer, title: "Drawer"

  @pages [
    {"inbox", "Inbox", "mail"},
    {"sent", "Sent", "send"},
    {"settings", "Settings", "settings"}
  ]

  @impl GalleryWeb.WidgetScreen
  @doc "Starts on the inbox, with the menu closed."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, page: "inbox", drawer_open: false)

  @impl GalleryWeb.WidgetScreen
  @doc "Adds the menu `IconButton` that opens the drawer."
  @spec actions(map()) :: [Widget.t()]
  def actions(_assigns) do
    [
      Widget.new("IconButton",
        id: "menu",
        icon: "menu",
        label: "Open menu",
        events: [on_press: "open_menu"]
      )
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the current page."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    {_value, label, _icon} = List.keyfind(@pages, assigns.page, 0)
    [Widget.new("Text", [id: "page-value"], ["Current page: #{label}"])]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "Puts the `Drawer` into the `Scaffold`."
  @spec slots(map()) :: [Widget.t()]
  def slots(assigns) do
    items =
      for {value, label, icon} <- @pages do
        Widget.new("NavigationItem",
          id: "drawer-#{value}",
          label: label,
          value: value,
          icon: icon
        )
      end

    [
      Widget.new(
        "Drawer",
        [
          id: "drawer",
          label: "Menu",
          selected: assigns.page,
          open: assigns.drawer_open,
          opener: "menu",
          events: [on_select: "page", on_close: "close_menu"]
        ],
        items
      )
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc """
  `"open_menu"` opens the drawer, `"close_menu"` closes it, and `"page"`
  selects the chosen page and closes it.
  """
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("open_menu", _event, screen), do: {:noreply, assign(screen, drawer_open: true)}
  def demo_event("close_menu", _event, screen), do: {:noreply, assign(screen, drawer_open: false)}

  def demo_event("page", %Event{value: value}, screen) do
    if List.keymember?(@pages, value, 0),
      do: {:noreply, assign(screen, page: value, drawer_open: false)},
      else: {:noreply, screen}
  end
end
