# This file is also compiled into the test build of `live_view_native`
# (root `mix.exs`, `elixirc_paths(:test)`, see docs/adr/R-011.md), so the
# main suite can test it. It must depend only on Phoenix and
# `:live_view_native`, never on another `Counter` or `CounterWeb` module, and
# it must stay the only file in this directory.
defmodule CounterWeb.CounterLive do
  @moduledoc """
  A counter: a text label and two buttons, written with
  `LiveViewNative.UI.App`.

  ## Hotkeys

    * `Alt+ArrowUp` increments the count (the `:increment` action, `+` button).
    * `Alt+ArrowDown` decrements it (the `:decrement` action, `−` button).

  Both have a modifier, so they are not single-character shortcuts (WCAG
  2.1.4). They are shown on the buttons and exposed with
  `aria-keyshortcuts`. They can be remapped or turned off by sending the
  view `{:remap_hotkey, id, hotkey}` or `{:disable_hotkey, id}`.

  ## Labels

  The label reads `"Count: N"` so it is meaningful when read alone. The minus
  button's label is U+2212 MINUS SIGN, written `"\\u2212"` in the source so it
  is not mistaken for a hyphen. Screen readers often skip a hyphen-minus.

  ## Known gap

  The new count is not yet announced to screen readers when it changes (WCAG
  4.1.3). The library has no live regions yet; R-063 adds them.
  """
  use Phoenix.LiveView
  use LiveViewNative.UI.App, title: "Counter"

  require Logger

  alias LiveViewNative.UI.{Action, Event, Widget}
  alias LiveViewNative.UI.Action.Keymap

  @impl Phoenix.LiveView
  @doc "Starts the count at 0 with the default keymap."
  @spec mount(map(), map(), Phoenix.LiveView.Socket.t()) :: {:ok, Phoenix.LiveView.Socket.t()}
  def mount(_params, _session, socket) do
    {:ok, keymap} =
      Keymap.new([
        Action.new!(id: :increment, label: "Increment", hotkeys: %{default: "Alt+ArrowUp"}),
        Action.new!(id: :decrement, label: "Decrement", hotkeys: %{default: "Alt+ArrowDown"})
      ])

    {:ok, assign(socket, count: 0, keymap: keymap)}
  end

  @impl LiveViewNative.UI.App
  @doc "Returns the current keymap."
  @spec keymap(map()) :: Keymap.t()
  def keymap(assigns), do: assigns.keymap

  @impl LiveViewNative.UI.App
  @doc "Returns the widget tree: the count label, then the minus and plus buttons."
  @spec widget_tree(map()) :: Widget.t()
  def widget_tree(assigns) do
    Widget.new("Column", [], [
      Widget.new("Text", [id: "count"], ["Count: #{assigns.count}"]),
      Widget.new("Button",
        id: "dec",
        label: "\u2212",
        action: "decrement",
        events: [on_press: "dec"]
      ),
      Widget.new("Button",
        id: "inc",
        label: "+",
        action: "increment",
        events: [on_press: "inc"]
      )
    ])
  end

  @impl Phoenix.LiveView
  @doc "Handles a press of `+` (`\"inc\"`) or `−` (`\"dec\"`), by pointer, keyboard or hotkey."
  @spec handle_event(String.t(), Event.t(), Phoenix.LiveView.Socket.t()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_event("inc", %Event{}, socket), do: {:noreply, update(socket, :count, &(&1 + 1))}
  def handle_event("dec", %Event{}, socket), do: {:noreply, update(socket, :count, &(&1 - 1))}

  @impl Phoenix.LiveView
  @doc """
  Changes the keymap. An extension point for a settings screen, not a UI.

    * `{:disable_hotkey, id}` turns off the `:web` hotkey of action `id`.
    * `{:remap_hotkey, id, hotkey}` sets the `:web` hotkey of action `id`,
      for example `"Alt+Shift+ArrowUp"`.

  If the change is invalid, the old keymap is kept and a warning is logged.
  """
  @spec handle_info(
          {:disable_hotkey, atom()} | {:remap_hotkey, atom(), String.t()},
          Phoenix.LiveView.Socket.t()
        ) :: {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_info({:disable_hotkey, id}, socket) do
    {:noreply, put_keymap(socket, Keymap.disable(socket.assigns.keymap, id, :web))}
  end

  def handle_info({:remap_hotkey, id, hotkey}, socket) do
    {:noreply, put_keymap(socket, Keymap.remap(socket.assigns.keymap, id, :web, hotkey))}
  end

  defp put_keymap(socket, {:ok, keymap}), do: assign(socket, :keymap, keymap)

  defp put_keymap(socket, {:error, error}) do
    Logger.warning("Counter keymap not changed: #{inspect(error.reason)}")
    socket
  end
end
