defmodule LiveViewNativeTest.UI.AnimationsAppLive do
  @moduledoc false
  # Not routed; mounted with `live_isolated/3` (R-033). An App with the three
  # implicit animation widgets:
  #
  #   * `AnimatedOpacity#fade` (`opacity` from `:opacity`) around
  #     `Button#save` (action `save`, Alt+S);
  #   * `AnimatedSwitcher#panel` whose child is `Button#<:panel>`;
  #   * `AnimatedContainer#box` around `Button#open` (`color` from `:color`).
  #
  # `send(view.pid, {:observe, self()})` makes it report every event to the
  # test process; `{:assign, attrs}` changes assigns. See docs/adr/R-033.md.
  use Phoenix.LiveView
  use LiveViewNative.UI.App, title: "Animations"

  alias LiveViewNative.UI.{Action, Event, Widget}
  alias LiveViewNative.UI.Action.Keymap

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok, assign(socket, opacity: 1, panel: "a", color: :surface, observer: nil)}
  end

  @impl LiveViewNative.UI.App
  def keymap(_assigns) do
    {:ok, keymap} = Keymap.new([Action.new!(id: :save, label: "Save", hotkeys: %{web: "Alt+S"})])
    keymap
  end

  @impl LiveViewNative.UI.App
  def widget_tree(assigns) do
    Widget.new("Column", [id: "page"], [
      Widget.new("AnimatedOpacity", [id: "fade", opacity: assigns.opacity], [
        Widget.new("Button",
          id: "save",
          label: "Save",
          action: "save",
          events: [on_press: "save"]
        )
      ]),
      Widget.new("AnimatedSwitcher", [id: "panel"], [
        Widget.new("Button",
          id: assigns.panel,
          label: "Panel #{assigns.panel}",
          events: [on_press: "panel"]
        )
      ]),
      Widget.new("AnimatedContainer", [id: "box", padding: 16, color: assigns.color], [
        Widget.new("Button", id: "open", label: "Open", events: [on_press: "open"])
      ])
    ])
  end

  @impl Phoenix.LiveView
  def handle_event(name, %Event{} = event, socket) do
    if pid = socket.assigns.observer, do: send(pid, {:lvn_event, name, event})
    {:noreply, socket}
  end

  @impl Phoenix.LiveView
  def handle_info({:observe, pid}, socket), do: {:noreply, assign(socket, :observer, pid)}
  def handle_info({:assign, attrs}, socket), do: {:noreply, assign(socket, attrs)}
end
