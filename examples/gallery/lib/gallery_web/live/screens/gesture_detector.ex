defmodule GalleryWeb.Screens.GestureDetector do
  @moduledoc """
  The `GestureDetector` screen: a photo card that reacts to tap, double
  tap, long press and the four swipes, and shows the last gesture. Every
  gesture other than tap also has a visible button that sends the same
  event with one click (WCAG 2.5.1).
  """
  use GalleryWeb.WidgetScreen, name: :gesture_detector, title: "GestureDetector"

  @gestures %{
    on_tap: "tap",
    on_double_tap: "double tap",
    on_long_press: "long press",
    on_swipe_left: "swipe left",
    on_swipe_right: "swipe right",
    on_swipe_up: "swipe up",
    on_swipe_down: "swipe down"
  }

  @impl GalleryWeb.WidgetScreen
  @doc "Starts with no gesture."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, last: "none")

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the `GestureDetector` with a label for every gesture, and the last gesture."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    events = for event <- Map.keys(@gestures), do: {event, "gesture"}

    [
      Widget.new(
        "GestureDetector",
        [
          id: "photo",
          label: "Photo card",
          double_tap_label: "Double tap: like",
          long_press_label: "Long press: show options",
          swipe_left_label: "Swipe left: next photo",
          swipe_right_label: "Swipe right: previous photo",
          swipe_up_label: "Swipe up: show details",
          swipe_down_label: "Swipe down: close",
          events: Enum.sort(events)
        ],
        [
          Widget.new("Container", [id: "photo-surface", padding: 16, border: 1, radius: 8], [
            Widget.new("Text", [id: "photo-text"], ["Photo of a green hill"])
          ])
        ]
      ),
      Widget.new("Text", [id: "last-gesture"], ["Last gesture: #{assigns.last}"])
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"gesture\"` shows which gesture was received."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("gesture", %Event{event: event}, screen) do
    case Map.fetch(@gestures, event) do
      {:ok, name} -> {:noreply, assign(screen, last: name)}
      :error -> {:noreply, screen}
    end
  end
end
