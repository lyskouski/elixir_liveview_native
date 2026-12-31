defmodule GalleryWeb.Screens.LinearProgress do
  @moduledoc """
  The `LinearProgress` screen: an upload bar with its value as text, a
  button that advances it, and a bar of unknown duration.
  """
  use GalleryWeb.WidgetScreen, name: :linear_progress, title: "LinearProgress"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts at 40 percent."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, uploaded: 40)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a determinate and an indeterminate `LinearProgress`, and the advance button."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new("LinearProgress",
        id: "upload",
        label: "Upload",
        value: assigns.uploaded,
        value_text: "#{assigns.uploaded} %"
      ),
      Widget.new("Button",
        id: "advance",
        label: "Upload 20 % more",
        events: [on_press: "advance"]
      ),
      Widget.new("LinearProgress", id: "sync", label: "Syncing contacts")
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"advance\"` adds 20 percent, up to 100."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("advance", _event, screen),
    do: {:noreply, update(screen, :uploaded, &min(&1 + 20, 100))}
end
