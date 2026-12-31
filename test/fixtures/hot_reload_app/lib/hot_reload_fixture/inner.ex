defmodule HotReloadFixture.InnerList do
  @moduledoc false
  use LiveViewNative.UI.Screen, name: :inner_list, title: "Inner list"

  alias LiveViewNative.UI.Widget

  @impl true
  def render(_assigns) do
    Widget.new("Column", [], [
      Widget.new("Text", [id: "inner-list-title"], ["Inner list"]),
      Widget.new("Button", id: "open-item", label: "Open item", events: [on_press: "open"])
    ])
  end

  @impl true
  def handle_event("open", _event, screen), do: {:push, :inner_item, screen}
end

defmodule HotReloadFixture.InnerItem do
  @moduledoc false
  use LiveViewNative.UI.Screen, name: :inner_item, title: "Inner item"

  alias LiveViewNative.UI.Widget

  @impl true
  def render(_assigns) do
    Widget.new("Column", [], [
      Widget.new("Text", [id: "inner-item-title"], ["Inner item"]),
      Widget.new("Button", id: "item-back", label: "Back to list", events: [on_press: "back"])
    ])
  end

  @impl true
  def handle_event("back", _event, screen), do: {:pop, screen}
end
