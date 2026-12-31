defmodule GalleryWeb.Screens.TextButton do
  @moduledoc "The `TextButton` screen: a minor \"Skip intro\" action."
  use GalleryWeb.WidgetScreen, name: :text_button, title: "TextButton"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts with the intro shown."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, skipped: false)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the `TextButton` and whether the intro was skipped."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new("TextButton", id: "skip", label: "Skip intro", events: [on_press: "skip"]),
      Widget.new("Text", [id: "skip-state"], [
        if(assigns.skipped, do: "Intro skipped", else: "Intro playing")
      ])
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"skip\"` marks the intro as skipped."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("skip", _event, screen), do: {:noreply, assign(screen, skipped: true)}
end
