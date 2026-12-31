defmodule GalleryWeb.Screens.Button do
  @moduledoc """
  The `Button` screen: a button bound to the keymap action `"demo"`
  (`Alt+Shift+D`), which shows its hotkey, and a counter of its presses.
  """
  use GalleryWeb.WidgetScreen, name: :button, title: "Button"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts with no presses."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, runs: 0)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the filled demo `Button` with its hotkey, and the press count."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new("Button",
        id: "demo-button",
        label: "Run demo action",
        action: "demo",
        events: [on_press: "demo"]
      ),
      Widget.new("Text", [id: "demo-count"], ["Demo action ran #{assigns.runs} times"])
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"demo\"` counts one press, from a click, Enter, Space or the hotkey."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("demo", _event, screen), do: {:noreply, update(screen, :runs, &(&1 + 1))}
end
