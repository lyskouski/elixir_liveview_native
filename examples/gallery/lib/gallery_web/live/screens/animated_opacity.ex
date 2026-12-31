defmodule GalleryWeb.Screens.AnimatedOpacity do
  @moduledoc """
  The `AnimatedOpacity` screen: a hint that fades out and in when the
  toggle is pressed. Hidden, it is also hidden from screen readers.
  """
  use GalleryWeb.WidgetScreen, name: :animated_opacity, title: "AnimatedOpacity"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts with the hint visible."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, visible: true)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the toggle, the state as text and the `AnimatedOpacity` with the default duration."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new("Button",
        id: "toggle-hint",
        label: if(assigns.visible, do: "Hide hint", else: "Show hint"),
        events: [on_press: "toggle"]
      ),
      Widget.new("Text", [id: "hint-state"], [
        "Hint visible: #{if assigns.visible, do: "yes", else: "no"}"
      ]),
      Widget.new(
        "AnimatedOpacity",
        [id: "fading-hint", opacity: if(assigns.visible, do: 1, else: 0)],
        [
          Widget.new("Text", [id: "hint"], ["Tip: press Alt+Shift+ArrowLeft to go back."])
        ]
      )
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"toggle\"` hides or shows the hint."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("toggle", _event, screen), do: {:noreply, update(screen, :visible, &(not &1))}
end
