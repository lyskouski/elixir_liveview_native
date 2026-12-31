defmodule GalleryWeb.Screens.Badge do
  @moduledoc """
  The `Badge` screen: an unread count on a mail button. The count is also
  in the button's description and in a visible text, so it is never shown
  by color alone.
  """
  use GalleryWeb.WidgetScreen, name: :badge, title: "Badge"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts with three unread messages."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, unread: 3)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a `Badge` on an `IconButton` and the unread count."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new(
        "Badge",
        [id: "mail-badge", label: "#{assigns.unread} unread messages", count: assigns.unread],
        [
          Widget.new("IconButton",
            id: "mail",
            icon: "mail",
            label: "Messages",
            events: [on_press: "read"]
          )
        ]
      ),
      Widget.new("Text", [id: "unread"], ["Unread messages: #{assigns.unread}"])
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"read\"` marks every message as read."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("read", _event, screen), do: {:noreply, assign(screen, unread: 0)}
end
