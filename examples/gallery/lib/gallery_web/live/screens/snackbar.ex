defmodule GalleryWeb.Screens.Snackbar do
  @moduledoc """
  The `Snackbar` screen: "Show message" shows "Message sent" in a status
  region. Screen readers announce it without moving focus, which stays on
  the button. It closes through its dismiss button, Escape or its timer.
  """
  use GalleryWeb.WidgetScreen, name: :snackbar, title: "Snackbar"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts with no message."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, open: false)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the \"Show message\" button and the `Snackbar`."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new("Button", id: "show-message", label: "Show message", events: [on_press: "show"]),
      Widget.new("Snackbar",
        id: "sent",
        message: "Message sent",
        open: assigns.open,
        events: [on_dismiss: "hide"]
      )
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"show\"` opens the snackbar; `\"hide\"` closes it."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("show", _event, screen), do: {:noreply, assign(screen, open: true)}
  def demo_event("hide", _event, screen), do: {:noreply, assign(screen, open: false)}
end
