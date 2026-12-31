defmodule HotReloadFixture.First do
  @moduledoc false
  use LiveViewNative.UI.Screen, name: :first, title: "First"

  alias LiveViewNative.UI.Widget

  @impl true
  def mount(_params, screen), do: {:ok, assign(screen, name: "", count: 0)}

  @impl true
  def render(assigns) do
    Widget.new("Column", [], [
      Widget.new("Text", [id: "first-title"], ["First screen"]),
      Widget.new("TextField",
        id: "name",
        label: "Your name",
        value: assigns.name,
        events: [on_change: "name"]
      ),
      Widget.new("Text", [id: "count"], [Integer.to_string(assigns.count)]),
      Widget.new("Button", id: "inc", label: "Add", events: [on_press: "inc"]),
      Widget.new("Button", id: "next", label: "Next", action: "next", events: [on_press: "next"])
    ])
  end

  @impl true
  def handle_event("name", event, screen), do: {:noreply, assign(screen, :name, event.value)}

  def handle_event("inc", _event, screen) do
    {:noreply, update(screen, :count, &(&1 + 1))}
  end

  def handle_event("next", _event, screen), do: {:push, :second, screen}
end
