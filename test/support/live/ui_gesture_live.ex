defmodule LiveViewNativeTest.UI.GestureAppLive do
  @moduledoc false
  # Not routed; mounted with `live_isolated/3` (R-034). An App with:
  #
  #   * `GestureDetector#row` around a `Container` with a `Text`, binding
  #     all seven gesture events, each with its own keymap action;
  #   * `GestureDetector#plain` binding only `on_swipe_left`, so its surface
  #     is a named group, not a button;
  #   * `AnimatedOpacity#fade` (`opacity` from `:opacity`) around
  #     `GestureDetector#faded`, which binds `on_tap` and `on_long_press`;
  #   * `Button#open-dialog` and `Dialog#confirm` (`open` from `:modal`).
  #
  # `:disabled` and `:swipe_left_disabled` set those props of `row`. The
  # tree has no platform check: it is the same on every renderer.
  #
  # `send(view.pid, {:observe, self()})` makes it report every event to the
  # test process; `{:assign, attrs}` changes assigns; `{:remap, id, hotkey}`,
  # `{:disable_hotkey, id}`, `{:disable_action, id}` and
  # `:disable_single_character` change the keymap. See docs/adr/R-034.md.
  use Phoenix.LiveView
  use LiveViewNative.UI.App, title: "Gestures"

  alias LiveViewNative.UI.{Action, Event, Widget}
  alias LiveViewNative.UI.Action.Keymap

  @actions [
    open: "Alt+O",
    like: "Alt+L",
    menu: "Alt+M",
    archive: "Alt+A",
    pin: "Alt+P",
    refresh: "Alt+R",
    hide: "Alt+H"
  ]

  @doc false
  def default_keymap do
    {:ok, keymap} =
      @actions
      |> Enum.map(fn {id, key} ->
        Action.new!(
          id: id,
          label: id |> Atom.to_string() |> String.capitalize(),
          hotkeys: %{web: key}
        )
      end)
      |> Keymap.new()

    keymap
  end

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       disabled: false,
       swipe_left_disabled: false,
       opacity: 1,
       modal: false,
       keymap: default_keymap(),
       observer: nil
     )}
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap

  @impl LiveViewNative.UI.App
  def widget_tree(assigns) do
    Widget.new("Column", [id: "page"], [
      Widget.new(
        "GestureDetector",
        [
          id: "row",
          label: "Message from Ada",
          disabled: assigns.disabled,
          action: "open",
          double_tap_label: "Like message",
          double_tap_action: "like",
          long_press_label: "More options",
          long_press_action: "menu",
          swipe_left_label: "Archive message",
          swipe_left_action: "archive",
          swipe_left_disabled: assigns.swipe_left_disabled,
          swipe_right_label: "Pin message",
          swipe_right_action: "pin",
          swipe_up_label: "Refresh",
          swipe_up_action: "refresh",
          swipe_down_label: "Hide message",
          swipe_down_action: "hide",
          events: [
            on_tap: "open",
            on_double_tap: "like",
            on_long_press: "menu",
            on_swipe_left: "archive",
            on_swipe_right: "pin",
            on_swipe_up: "refresh",
            on_swipe_down: "hide"
          ]
        ],
        [Widget.new("Container", [padding: 8], [Widget.new("Text", [], ["Ada: see you at 5"])])]
      ),
      Widget.new(
        "GestureDetector",
        [
          id: "plain",
          label: "Message from Grace",
          swipe_left_label: "Archive Grace's message",
          events: [on_swipe_left: "archive"]
        ],
        [Widget.new("Text", [], ["Grace: done"])]
      ),
      Widget.new("AnimatedOpacity", [id: "fade", opacity: assigns.opacity], [
        Widget.new(
          "GestureDetector",
          [
            id: "faded",
            label: "Hidden message",
            long_press_label: "More options for the hidden message",
            events: [on_tap: "open", on_long_press: "menu"]
          ],
          [Widget.new("Text", [], ["Hidden"])]
        )
      ]),
      Widget.new("Button", id: "open-dialog", label: "Delete", events: [on_press: "ask"]),
      Widget.new(
        "Dialog",
        [
          id: "confirm",
          title: "Delete message?",
          opener: "open-dialog",
          open: assigns.modal,
          events: [on_result: "answer", on_dismiss: "close"]
        ],
        [Widget.new("DialogAction", label: "Cancel", value: "cancel")]
      )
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
