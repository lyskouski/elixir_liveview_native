defmodule GalleryWeb.Screens.TextField do
  @moduledoc "The `TextField` screen: a name field and a greeting that follows what is typed."
  use GalleryWeb.WidgetScreen, name: :text_field, title: "TextField"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts with an empty name."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, name: "")

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the `TextField` and the greeting."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new("TextField",
        id: "name",
        label: "Your name",
        value: assigns.name,
        placeholder: "Ada",
        events: [on_change: "name"]
      ),
      Widget.new("Text", [id: "greeting"], ["Hello, #{greeting(assigns.name)}"])
    ]
  end

  defp greeting(name) do
    case String.trim(name) do
      "" -> "stranger"
      trimmed -> trimmed
    end
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"name\"` keeps the typed text."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("name", %Event{value: value}, screen),
    do: {:noreply, assign(screen, name: value)}
end
