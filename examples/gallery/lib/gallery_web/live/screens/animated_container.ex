defmodule GalleryWeb.Screens.AnimatedContainer do
  @moduledoc """
  The `AnimatedContainer` screen: a box whose padding grows and shrinks
  smoothly when "Toggle size" is pressed. The library stylesheet makes the
  change instant under `prefers-reduced-motion: reduce`.
  """
  use GalleryWeb.WidgetScreen, name: :animated_container, title: "AnimatedContainer"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts small."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, large: false)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the toggle, the size as text and the `AnimatedContainer` with the default duration."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new("Button", id: "toggle-size", label: "Toggle size", events: [on_press: "toggle"]),
      Widget.new("Text", [id: "size-state"], [
        "Size: #{if assigns.large, do: "large", else: "small"}"
      ]),
      Widget.new(
        "AnimatedContainer",
        [
          id: "growing-box",
          padding: if(assigns.large, do: 32, else: 8),
          border: 1,
          radius: 8,
          color: :surface
        ],
        [Widget.new("Text", [id: "growing-text"], ["This box animates its padding."])]
      )
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"toggle\"` flips the size."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("toggle", _event, screen), do: {:noreply, update(screen, :large, &(not &1))}
end
