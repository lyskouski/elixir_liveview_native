defmodule GalleryWeb.Screens.IconButton do
  @moduledoc """
  The `IconButton` screen: a heart button named "Add to favorites", whose
  state is also shown as text.
  """
  use GalleryWeb.WidgetScreen, name: :icon_button, title: "IconButton"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts as not a favorite."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, favorite: false)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the `IconButton` and the favorite state as text."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new("IconButton",
        id: "favorite",
        icon: "favorite",
        label: if(assigns.favorite, do: "Remove from favorites", else: "Add to favorites"),
        events: [on_press: "favorite"]
      ),
      Widget.new("Text", [id: "favorite-state"], [
        "Favorite: #{if assigns.favorite, do: "yes", else: "no"}"
      ])
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"favorite\"` flips the favorite state."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("favorite", _event, screen), do: {:noreply, update(screen, :favorite, &(not &1))}
end
