defmodule GalleryWeb.Screens.Tooltip do
  @moduledoc """
  The `Tooltip` screen: an icon-only "Refresh" button with a tooltip that
  explains it, shown on hover, on keyboard focus and after a long press.
  """
  use GalleryWeb.WidgetScreen, name: :tooltip, title: "Tooltip"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts with no refresh."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, refreshes: 0)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a `Tooltip` around an `IconButton`, and the refresh count."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new("Tooltip", [id: "refresh-tip", message: "Loads the newest messages"], [
        Widget.new("IconButton",
          id: "refresh",
          icon: "refresh",
          label: "Refresh",
          events: [on_press: "refresh"]
        )
      ]),
      Widget.new("Text", [id: "refresh-count"], ["Refreshed: #{assigns.refreshes} times"])
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"refresh\"` counts one refresh."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("refresh", _event, screen),
    do: {:noreply, update(screen, :refreshes, &(&1 + 1))}
end
