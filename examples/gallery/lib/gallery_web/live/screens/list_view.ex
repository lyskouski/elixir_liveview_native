defmodule GalleryWeb.Screens.ListView do
  @moduledoc """
  The `ListView` screen: a list of fruit whose items can be selected. The
  items are static children, because screens do not support streams.
  """
  use GalleryWeb.WidgetScreen, name: :list_view, title: "ListView"

  @fruit [{"apple", "Apple"}, {"banana", "Banana"}, {"cherry", "Cherry"}, {"plum", "Plum"}]

  @impl GalleryWeb.WidgetScreen
  @doc "Starts with nothing picked."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, picked: "none")

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the selectable `ListView` and the picked fruit."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    items = for {id, label} <- @fruit, do: Widget.new("Text", [id: id], [label])

    [
      Widget.new("ListView", [id: "fruit", label: "Fruit", events: [on_select: "pick"]], items),
      Widget.new("Text", [id: "picked"], ["Picked: #{assigns.picked}"])
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"pick\"` shows the selected fruit; an unknown item id is ignored."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("pick", %Event{value: value}, screen) do
    case List.keyfind(@fruit, value, 0) do
      {_id, label} -> {:noreply, assign(screen, picked: label)}
      nil -> {:noreply, screen}
    end
  end
end
