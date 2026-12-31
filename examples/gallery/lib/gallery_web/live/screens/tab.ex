defmodule GalleryWeb.Screens.Tab do
  @moduledoc """
  The `Tab` screen: tabs with icons, one of them disabled, inside a
  `TabBar`, the only parent a `Tab` can have.
  """
  use GalleryWeb.WidgetScreen, name: :tab, title: "Tab"

  @tabs [
    {"home", "Home", "home", false},
    {"inbox", "Inbox", "mail", false},
    {"archive", "Archive (empty)", "download", true}
  ]

  @impl GalleryWeb.WidgetScreen
  @doc "Starts on Home."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, tab: "home")

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a `TabBar` of three `Tab`s with icons, the last one disabled, and the panel."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    tabs =
      for {value, label, icon, disabled} <- @tabs do
        Widget.new("Tab",
          id: "mail-tab-#{value}",
          label: label,
          value: value,
          icon: icon,
          disabled: disabled
        )
      end

    {_value, label, _icon, _disabled} = List.keyfind(@tabs, assigns.tab, 0)

    [
      Widget.new(
        "TabBar",
        [
          id: "mail-tabs",
          label: "Mail folders",
          selected: assigns.tab,
          panel: "mail-panel",
          events: [on_select: "tab"]
        ],
        tabs
      ),
      Widget.new("Column", [id: "mail-panel"], [
        Widget.new("Text", [id: "mail-showing"], ["Showing: #{label}"])
      ])
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"tab\"` selects the chosen tab; an unknown or disabled value is ignored."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("tab", %Event{value: value}, screen) do
    case List.keyfind(@tabs, value, 0) do
      {_value, _label, _icon, false} -> {:noreply, assign(screen, tab: value)}
      _other -> {:noreply, screen}
    end
  end
end
