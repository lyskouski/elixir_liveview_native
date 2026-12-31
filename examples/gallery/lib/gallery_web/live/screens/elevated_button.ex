defmodule GalleryWeb.Screens.ElevatedButton do
  @moduledoc "The `ElevatedButton` screen: a raised \"Save draft\" button and a save counter."
  use GalleryWeb.WidgetScreen, name: :elevated_button, title: "ElevatedButton"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts with no saves."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, saves: 0)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the `ElevatedButton` and the save count."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new("ElevatedButton",
        id: "save-draft",
        label: "Save draft",
        events: [on_press: "save"]
      ),
      Widget.new("Text", [id: "save-count"], ["Drafts saved: #{assigns.saves}"])
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"save\"` counts one save."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("save", _event, screen), do: {:noreply, update(screen, :saves, &(&1 + 1))}
end
