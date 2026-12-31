defmodule GalleryWeb.Screens.Scaffold do
  @moduledoc """
  The `Scaffold` screen. Every gallery screen is a `Scaffold`, and one
  `Scaffold` cannot hold another (`:nested_scaffold`), so this screen
  explains the shell it is in and adds a search action to its bar.
  """
  use GalleryWeb.WidgetScreen, name: :scaffold, title: "Scaffold"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts with no searches."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, searches: 0)

  @impl GalleryWeb.WidgetScreen
  @doc "Adds a search `IconButton` to the `AppBar`."
  @spec actions(map()) :: [Widget.t()]
  def actions(_assigns) do
    [
      Widget.new("IconButton",
        id: "search",
        icon: "search",
        label: "Search",
        events: [on_press: "search"]
      )
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "Renders an explanation of the shell's parts and the search count."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new("Text", [id: "scaffold-intro"], [
        "This page is a Scaffold. The bar above is its AppBar, this text is its body, " <>
          "the page's one main region. A Scaffold can also hold a drawer, a bottom bar " <>
          "and a floating action button."
      ]),
      Widget.new("Text", [id: "search-count"], ["Searches: #{assigns.searches}"])
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"search\"` counts one search."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("search", _event, screen), do: {:noreply, update(screen, :searches, &(&1 + 1))}
end
