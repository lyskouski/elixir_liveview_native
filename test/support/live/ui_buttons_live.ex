defmodule LiveViewNativeTest.UI.ButtonsAppLive do
  @moduledoc false
  # Not routed; mounted with `live_isolated/3` (R-025). One of each new
  # button widget in a Row, each bound to its own action and to the
  # "press" handler. The handle_info clauses disable buttons and change the
  # keymap the way an app would. See docs/adr/R-025.md.
  use Phoenix.LiveView
  use LiveViewNative.UI.App, title: "Buttons"

  alias LiveViewNative.UI.{Action, Event, Widget}
  alias LiveViewNative.UI.Action.Keymap

  @doc false
  # `{id, type, extra props, action, :web hotkey}` per button, in tree order.
  def buttons do
    [
      {"elevated", "ElevatedButton", [label: "Elevated"], "elevated", "Ctrl+E"},
      {"text", "TextButton", [label: "Text"], "text", "Ctrl+Shift+T"},
      {"outlined", "OutlinedButton", [label: "Outlined"], "outlined", "Ctrl+Shift+O"},
      {"icon", "IconButton", [icon: "delete", label: "Delete"], "icon", "Ctrl+D"},
      {"fab", "FloatingActionButton", [icon: "add", label: "New"], "fab", "Ctrl+N"}
    ]
  end

  @doc false
  def default_keymap do
    {:ok, keymap} =
      buttons()
      |> Enum.map(fn {_id, _type, props, action, hotkey} ->
        Action.new!(
          id: String.to_atom(action),
          label: Keyword.fetch!(props, :label),
          hotkeys: %{web: hotkey}
        )
      end)
      |> Keymap.new()

    keymap
  end

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       keymap: default_keymap(),
       disabled: MapSet.new(),
       extended: false,
       observer: nil
     )}
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap

  @impl LiveViewNative.UI.App
  def widget_tree(assigns) do
    Widget.new(
      "Row",
      [],
      for {id, type, props, action, _hotkey} <- buttons() do
        extra = if type == "FloatingActionButton", do: [extended: assigns.extended], else: []

        Widget.new(
          type,
          [
            id: id,
            action: action,
            disabled: MapSet.member?(assigns.disabled, id),
            events: [on_press: "press"]
          ] ++ props ++ extra
        )
      end
    )
  end

  @impl Phoenix.LiveView
  def handle_event("press", %Event{} = event, socket) do
    if pid = socket.assigns.observer, do: send(pid, {:lvn_event, "press", event})
    {:noreply, socket}
  end

  @impl Phoenix.LiveView
  def handle_info({:observe, pid}, socket), do: {:noreply, assign(socket, :observer, pid)}

  def handle_info({:disable, id}, socket),
    do: {:noreply, update(socket, :disabled, &MapSet.put(&1, id))}

  def handle_info({:enable, id}, socket),
    do: {:noreply, update(socket, :disabled, &MapSet.delete(&1, id))}

  def handle_info({:extended, extended}, socket),
    do: {:noreply, assign(socket, :extended, extended)}

  def handle_info({:set_enabled, id, enabled}, socket) do
    {:ok, keymap} = Keymap.set_enabled(socket.assigns.keymap, id, enabled)
    {:noreply, assign(socket, :keymap, keymap)}
  end
end
