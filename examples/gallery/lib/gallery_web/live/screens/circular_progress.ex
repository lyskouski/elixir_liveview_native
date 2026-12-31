defmodule GalleryWeb.Screens.CircularProgress do
  @moduledoc """
  The `CircularProgress` screen: a download ring with its value as text, a
  button that advances it, and a ring of unknown duration.
  """
  use GalleryWeb.WidgetScreen, name: :circular_progress, title: "CircularProgress"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts at 25 percent."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, downloaded: 25)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a determinate and an indeterminate `CircularProgress`, and the advance button."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new("CircularProgress",
        id: "download",
        label: "Download",
        value: assigns.downloaded,
        value_text: "#{assigns.downloaded} %",
        size: :large
      ),
      Widget.new("Button",
        id: "advance-download",
        label: "Download 25 % more",
        events: [on_press: "advance"]
      ),
      Widget.new("CircularProgress", id: "loading", label: "Loading messages", size: :small)
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"advance\"` adds 25 percent, up to 100."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("advance", _event, screen),
    do: {:noreply, update(screen, :downloaded, &min(&1 + 25, 100))}
end
