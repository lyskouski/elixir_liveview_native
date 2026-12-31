defmodule GalleryWeb.Screens.BottomSheet do
  @moduledoc """
  The `BottomSheet` screen: "Open share options" slides up a sheet with a
  "Copy link" button. It closes through that button or through Escape,
  the scrim or its close button, and focus returns to the opener.
  """
  use GalleryWeb.WidgetScreen, name: :bottom_sheet, title: "BottomSheet"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts closed, with nothing copied."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, open: false, copied: false)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the opener, the `BottomSheet` and whether the link was copied."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new("Button",
        id: "open-sheet",
        label: "Open share options",
        events: [on_press: "open"]
      ),
      Widget.new("Text", [id: "copied"], [
        "Link copied: #{if assigns.copied, do: "yes", else: "no"}"
      ]),
      Widget.new(
        "BottomSheet",
        [
          id: "share-sheet",
          title: "Share",
          open: assigns.open,
          opener: "open-sheet",
          events: [on_dismiss: "close"]
        ],
        [Widget.new("Button", id: "copy-link", label: "Copy link", events: [on_press: "copy"])]
      )
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"open\"` opens the sheet; `\"copy\"` copies and closes it; `\"close\"` closes it."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("open", _event, screen), do: {:noreply, assign(screen, open: true)}

  def demo_event("copy", _event, screen),
    do: {:noreply, assign(screen, open: false, copied: true)}

  def demo_event("close", _event, screen), do: {:noreply, assign(screen, open: false)}
end
