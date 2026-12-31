defmodule GalleryWeb.Screens.AppBar do
  @moduledoc """
  The `AppBar` screen. The bar at the top of this page is the screen's own
  `AppBar`: its title is the page's level 1 heading, and its actions are a
  share button and Back.
  """
  use GalleryWeb.WidgetScreen, name: :app_bar, title: "AppBar"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts with no shares."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, shares: 0)

  @impl GalleryWeb.WidgetScreen
  @doc "Adds a share `IconButton` to the `AppBar`, before Back."
  @spec actions(map()) :: [Widget.t()]
  def actions(_assigns) do
    [
      Widget.new("IconButton",
        id: "share",
        icon: "share",
        label: "Share",
        events: [on_press: "share"]
      )
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "Renders an explanation of the bar and the share count."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new("Text", [id: "app-bar-intro"], [
        "The bar above is an AppBar. Its title is the page heading, and its buttons " <>
          "are the page's actions."
      ]),
      Widget.new("Text", [id: "share-count"], ["Shared: #{assigns.shares} times"])
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"share\"` counts one share."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("share", _event, screen), do: {:noreply, update(screen, :shares, &(&1 + 1))}
end
