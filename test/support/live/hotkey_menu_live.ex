defmodule LiveViewNativeTest.UI.HotkeyMenu do
  @moduledoc false
  # Test-only views for desktop hotkeys in native menus (docs/adr/R-064.md).
  # The same actions, widget tree and handlers run once in an App-only
  # LiveView (`AppLive`) and once in a screen of a ScreenHost (`HostLive`).
  #
  # Every action has a Button bound to it with `on_press: "act"`, and the
  # same actions form the "File" menu, whose selections go to "menu". Both
  # handlers count the call in `assigns.calls`, append `{handler, %Event{}}`
  # to `assigns.events`, show the count in Text#calls as "Calls: N", and
  # send `{:hotkey_menu_call, handler, widget_id}` to the pid in the
  # :hotkey_menu_observer application env.
  #
  # The "set-menu" button queues `Command.set_menu/1` with the keymap. The
  # App also queues it on its connected mount when the
  # :hotkey_menu_on_mount application env is true (the e2e test).

  alias LiveViewNative.UI.{Action, Command, Event, Widget}
  alias LiveViewNative.UI.Action.Keymap

  @doc false
  def actions do
    [
      Action.new!(id: :open, label: "Open", hotkeys: %{default: "Mod+O"}),
      Action.new!(id: :save, label: "Save", hotkeys: %{default: "Mod+S"}),
      # A single character: never a native accelerator (2.1.4).
      Action.new!(id: :find, label: "Find", hotkeys: %{default: "/"}),
      Action.new!(id: :plain, label: "Plain"),
      # Turned off with Keymap.disable/3 in keymap/0.
      Action.new!(id: :off, label: "Turned off", hotkeys: %{default: "Mod+Shift+D"}),
      # Reserved by the system on :linux and :windows, free on :macos.
      Action.new!(id: :close_window, label: "Close window", hotkeys: %{default: "Alt+F4"}),
      # VoiceOver's key on :macos, free on :linux and :windows.
      Action.new!(id: :voiceover, label: "Speak", hotkeys: %{default: "Ctrl+Option+A"}),
      Action.new!(id: :locked, label: "Locked", enabled: false, hotkeys: %{default: "Mod+L"}),
      # Cmd+Q is allowed on :macos only for the action :quit.
      Action.new!(id: :quit, label: "Quit", hotkeys: %{default: "Mod+Q"})
    ]
  end

  @doc false
  def keymap do
    {:ok, keymap} = Keymap.new(actions())
    {:ok, keymap} = Keymap.disable(keymap, :off, :all)
    keymap
  end

  @doc false
  def initial_assigns, do: [events: [], calls: 0]

  @doc false
  def tree(assigns, keymap) do
    buttons =
      for action <- Keymap.actions(keymap) do
        Widget.new("Button",
          id: Atom.to_string(action.id),
          label: action.label,
          action: Atom.to_string(action.id),
          events: [on_press: "act"]
        )
      end

    set_menu =
      Widget.new("Button", id: "set-menu", label: "Set menu", events: [on_press: "set_menu"])

    Widget.new(
      "Column",
      [],
      [Widget.new("Text", [id: "calls"], ["Calls: #{assigns.calls}"])] ++ buttons ++ [set_menu]
    )
  end

  @doc false
  def set_menu!(keymap) do
    {:ok, command} =
      Command.set_menu(
        reply: "menu",
        keymap: keymap,
        menus: [%{label: "File", items: menu_items(keymap)}]
      )

    command
  end

  # The menu of the ticket: open, save, find, :separator, quit, then the
  # other actions in declaration order.
  defp menu_items(keymap) do
    {:ok, open} = Keymap.action(keymap, :open)
    {:ok, save} = Keymap.action(keymap, :save)
    {:ok, find} = Keymap.action(keymap, :find)
    {:ok, quit} = Keymap.action(keymap, :quit)

    rest = Enum.reject(Keymap.actions(keymap), &(&1.id in [:open, :save, :find, :quit]))
    [open, save, find, :separator, quit] ++ rest
  end

  @doc false
  # Returns `{assign_updates, commands}` for one event.
  def handle(handler, %Event{} = event, assigns, keymap) when handler in ["act", "menu"] do
    if pid = Application.get_env(:live_view_native, :hotkey_menu_observer) do
      send(pid, {:hotkey_menu_call, handler, event.widget_id})
    end

    {[calls: assigns.calls + 1, events: assigns.events ++ [{handler, event}]], [], keymap}
  end

  def handle("set_menu", _event, _assigns, keymap), do: {[], [set_menu!(keymap)], keymap}

  def handle(_handler, _event, _assigns, keymap), do: {[], [], keymap}
end

defmodule LiveViewNativeTest.UI.HotkeyClock do
  @moduledoc false
  # The test clock of the duplicate hotkey check (docs/adr/R-064.md, D8):
  # set `config :live_view_native, :hotkey_clock, {LiveViewNativeTest.UI.HotkeyClock, :now}`
  # and the time with `set/1`.
  def now(:millisecond), do: Application.get_env(:live_view_native, :hotkey_test_now, 0)

  def set(ms), do: Application.put_env(:live_view_native, :hotkey_test_now, ms)
end

defmodule LiveViewNativeTest.UI.HotkeyMenu.AppLive do
  @moduledoc false
  use Phoenix.LiveView
  use LiveViewNative.UI.App

  alias LiveViewNative.UI.Action.Keymap
  alias LiveViewNativeTest.UI.HotkeyMenu

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    keymap = HotkeyMenu.keymap()
    socket = assign(socket, [keymap: keymap] ++ HotkeyMenu.initial_assigns())

    if connected?(socket) and Application.get_env(:live_view_native, :hotkey_menu_on_mount) do
      {:ok, LiveViewNative.UI.App.command(socket, HotkeyMenu.set_menu!(keymap))}
    else
      {:ok, socket}
    end
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap

  @impl LiveViewNative.UI.App
  def widget_tree(assigns), do: HotkeyMenu.tree(assigns, assigns.keymap)

  @impl Phoenix.LiveView
  def handle_event(handler, %LiveViewNative.UI.Event{} = event, socket) do
    {updates, commands, _keymap} =
      HotkeyMenu.handle(handler, event, socket.assigns, socket.assigns.keymap)

    socket = assign(socket, updates)
    {:noreply, Enum.reduce(commands, socket, &LiveViewNative.UI.App.command(&2, &1))}
  end

  def handle_event(_handler, _params, socket), do: {:noreply, socket}

  # Test hooks: change the keymap, then (optionally) send set_menu again.
  @impl Phoenix.LiveView
  def handle_info({:remap, id, platform, hotkey, reply_to}, socket) do
    result = Keymap.remap(socket.assigns.keymap, id, platform, hotkey)
    send(reply_to, {:remapped, result})

    case result do
      {:ok, keymap} -> {:noreply, assign(socket, keymap: keymap)}
      {:error, _} -> {:noreply, socket}
    end
  end

  def handle_info(:set_menu, socket) do
    {:noreply, LiveViewNative.UI.App.command(socket, HotkeyMenu.set_menu!(socket.assigns.keymap))}
  end
end

defmodule LiveViewNativeTest.UI.HotkeyMenu.Screen do
  @moduledoc false
  # The only screen of `LiveViewNativeTest.UI.HotkeyMenu.HostLive`. Its
  # keymap is the host's, `HotkeyMenu.keymap/0`.
  use LiveViewNative.UI.Screen, name: :hotkey_menu, title: "Hotkey menu"

  alias LiveViewNativeTest.UI.HotkeyMenu

  @impl true
  def mount(_params, screen), do: {:ok, assign(screen, HotkeyMenu.initial_assigns())}

  @impl true
  def render(assigns), do: HotkeyMenu.tree(assigns, HotkeyMenu.keymap())

  @impl true
  def handle_event(handler, event, screen) do
    {updates, commands, _keymap} =
      HotkeyMenu.handle(handler, event, screen.assigns, HotkeyMenu.keymap())

    screen = assign(screen, updates)
    {:noreply, Enum.reduce(commands, screen, &LiveViewNative.UI.Screen.command(&2, &1))}
  end
end

defmodule LiveViewNativeTest.UI.HotkeyMenu.HostLive do
  @moduledoc false
  use Phoenix.LiveView
  use LiveViewNative.UI.ScreenHost, screens: [LiveViewNativeTest.UI.HotkeyMenu.Screen]

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok, assign(socket, keymap: LiveViewNativeTest.UI.HotkeyMenu.keymap())}
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap
end
