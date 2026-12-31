defmodule HotReloadFixture.PlainLive do
  # A UI App without screens or keymap, for the overlay and announcer of a
  # plain app.
  @moduledoc false
  use Phoenix.LiveView
  use LiveViewNative.UI.App, title: "Plain"

  alias LiveViewNative.UI.Widget

  @impl true
  def mount(_params, _session, socket), do: {:ok, assign(socket, count: 0)}

  @impl LiveViewNative.UI.App
  def widget_tree(assigns) do
    Widget.new("Column", [], [
      Widget.new("Text", [id: "plain-count"], [Integer.to_string(assigns.count)]),
      Widget.new("Button", id: "plain-inc", label: "Add", events: [on_press: "inc"])
    ])
  end

  @impl true
  def handle_event("inc", _event, socket), do: {:noreply, update(socket, :count, &(&1 + 1))}
end
