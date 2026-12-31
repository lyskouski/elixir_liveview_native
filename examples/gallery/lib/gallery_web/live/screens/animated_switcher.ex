defmodule GalleryWeb.Screens.AnimatedSwitcher do
  @moduledoc """
  The `AnimatedSwitcher` screen: a status text that fades in when it is
  replaced by the other one. The child's `id` is its key.
  """
  use GalleryWeb.WidgetScreen, name: :animated_switcher, title: "AnimatedSwitcher"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts offline."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, online: false)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the toggle and the `AnimatedSwitcher` with the default duration."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    child =
      if assigns.online,
        do: Widget.new("Text", [id: "status-online"], ["Status: online"]),
        else: Widget.new("Text", [id: "status-offline"], ["Status: offline"])

    [
      Widget.new("Button",
        id: "toggle-status",
        label: "Switch status",
        events: [on_press: "toggle"]
      ),
      Widget.new("AnimatedSwitcher", [id: "status"], [child])
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"toggle\"` replaces the status text."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("toggle", _event, screen), do: {:noreply, update(screen, :online, &(not &1))}
end
