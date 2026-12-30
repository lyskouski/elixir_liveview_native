defmodule LiveViewNativeTest.UI.DisplayAppLive do
  @moduledoc false
  # Not routed; mounted with `live_isolated/3` (R-032). An App showing
  # `LiveViewNativeTest.UI.DisplayScreens.tree/1`. `send(view.pid,
  # {:observe, self()})` makes it report every event to the test process;
  # the other handle_info clauses change assigns and the keymap the way an
  # app would. See docs/adr/R-032.md.
  use Phoenix.LiveView
  use LiveViewNative.UI.App, title: "Display"

  alias LiveViewNative.UI.Event
  alias LiveViewNative.UI.Action.Keymap
  alias LiveViewNativeTest.UI.DisplayScreens

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok,
     assign(
       socket,
       DisplayScreens.initial() ++ [keymap: DisplayScreens.default_keymap(), observer: nil]
     )}
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap

  @impl LiveViewNative.UI.App
  def widget_tree(assigns), do: DisplayScreens.tree(assigns)

  @impl Phoenix.LiveView
  def handle_event(name, %Event{} = event, socket) do
    if pid = socket.assigns.observer, do: send(pid, {:lvn_event, name, event})
    {:noreply, assign(socket, DisplayScreens.handle(name, socket.assigns))}
  end

  @impl Phoenix.LiveView
  def handle_info({:observe, pid}, socket), do: {:noreply, assign(socket, :observer, pid)}
  def handle_info({:assign, attrs}, socket), do: {:noreply, assign(socket, attrs)}

  def handle_info({:remap, id, hotkey}, socket) do
    {:ok, keymap} = Keymap.remap(socket.assigns.keymap, id, :web, hotkey)
    {:noreply, assign(socket, :keymap, keymap)}
  end

  def handle_info({:disable_hotkey, id}, socket) do
    {:ok, keymap} = Keymap.disable(socket.assigns.keymap, id, :web)
    {:noreply, assign(socket, :keymap, keymap)}
  end

  def handle_info({:disable_action, id}, socket) do
    {:ok, keymap} = Keymap.set_enabled(socket.assigns.keymap, id, false)
    {:noreply, assign(socket, :keymap, keymap)}
  end

  def handle_info(:disable_single_character, socket) do
    {:noreply, assign(socket, :keymap, Keymap.disable_single_character(socket.assigns.keymap))}
  end
end
