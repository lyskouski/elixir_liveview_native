defmodule GalleryWeb.Screens.OutlinedButton do
  @moduledoc "The `OutlinedButton` screen: a second action, \"Preview\", next to its result."
  use GalleryWeb.WidgetScreen, name: :outlined_button, title: "OutlinedButton"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts with no preview."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, previews: 0)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the `OutlinedButton` and the preview count."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new("OutlinedButton", id: "preview", label: "Preview", events: [on_press: "preview"]),
      Widget.new("Text", [id: "preview-count"], ["Previews opened: #{assigns.previews}"])
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"preview\"` counts one preview."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("preview", _event, screen),
    do: {:noreply, update(screen, :previews, &(&1 + 1))}
end
