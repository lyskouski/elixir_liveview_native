defmodule LiveViewNativeTest.UI.Services do
  @moduledoc false
  # Test-only views for desktop services (docs/adr/R-040.md). The same
  # widget tree, keymap and handlers run once in an App-only LiveView
  # (`AppLive`, commands through `App.command/2`) and once in a screen of a
  # ScreenHost (`HostLive`, commands through `Screen.command/2`), so a test
  # can check that both get the same events in the same order.
  #
  # Results go to "result", menu events to "menu" and tray events to
  # "tray". Every handled event is appended to `assigns.events` as
  # `{handler, %Event{}}`, and the last one is shown in Text#last-result.
  #
  # The tray icon is the :services_test_icon application env. With
  # :services_test_mount_notify set to true, mount queues a notification
  # with id "mounted".

  alias LiveViewNative.UI.{Action, Command, Event, Widget}
  alias LiveViewNative.UI.Action.Keymap

  @buttons [
    {"open-file", "Open file", "open_file"},
    {"open-files", "Open files", "open_files"},
    {"save-file", "Save file", "save_file"},
    {"notify", "Notify", "notify"},
    {"notify-silent", "Notify silently", "notify_silent"},
    {"set-menu", "Set menu", "set_menu"},
    {"clear-menu", "Clear menu", "clear_menu"},
    {"set-tray", "Set tray", "set_tray"},
    {"clear-tray", "Clear tray", "clear_tray"},
    {"inc", "Add one", "inc"}
  ]

  @doc false
  def buttons, do: @buttons

  @doc false
  def keymap do
    {:ok, keymap} =
      Keymap.new([Action.new!(id: :open_file, label: "Open file", hotkeys: %{web: "Ctrl+O"})])

    keymap
  end

  @doc false
  def initial_assigns, do: [events: [], count: 0]

  @doc false
  def mount_commands do
    if Application.get_env(:live_view_native, :services_test_mount_notify) do
      {:ok, notify} = Command.notify(id: "mounted", title: "Mounted", reply: "result")
      [notify]
    else
      []
    end
  end

  @doc false
  def tree(assigns) do
    last =
      case List.last(assigns.events) do
        nil -> "No result"
        {handler, %Event{} = e} -> "#{handler} #{e.event} #{e.widget_id} #{inspect(e.value)}"
      end

    buttons =
      for {id, label, handler} <- @buttons do
        props = [id: id, label: label, events: [on_press: handler]]
        props = if id == "open-file", do: Keyword.put(props, :action, "open_file"), else: props
        Widget.new("Button", props)
      end

    Widget.new(
      "Column",
      [],
      [
        Widget.new("Text", [id: "last-result"], [last]),
        Widget.new("Text", [id: "count"], ["Count: #{assigns.count}"])
      ] ++ buttons
    )
  end

  @doc false
  # Returns `{assign_updates, commands}` for one event.
  def handle(handler, event, assigns) when handler in ["result", "menu", "tray"] do
    {[events: assigns.events ++ [{handler, event}]], []}
  end

  def handle("inc", _event, assigns), do: {[count: assigns.count + 1], []}

  def handle(handler, _event, _assigns), do: {[], [command!(handler)]}

  @doc false
  def menu_actions do
    [
      Action.new!(id: :save, label: "Save"),
      Action.new!(id: :quit, label: "Quit", enabled: false)
    ]
  end

  @doc false
  def command!(handler) do
    {:ok, command} =
      case handler do
        "open_file" ->
          Command.open_file(
            id: "open",
            reply: "result",
            title: "Open notes",
            filters: [%{label: "Text", extensions: ["txt", "md"]}]
          )

        "open_files" ->
          Command.open_file(id: "open-many", reply: "result", title: "Open notes", multiple: true)

        "save_file" ->
          Command.save_file(
            id: "save",
            reply: "result",
            title: "Save notes",
            suggested_name: "notes.txt"
          )

        "notify" ->
          Command.notify(id: "note", title: "Saved", body: "Notes saved", reply: "result")

        "notify_silent" ->
          Command.notify(id: "silent", title: "Saved quietly")

        "set_menu" ->
          [save, quit] = menu_actions()

          Command.set_menu(
            reply: "menu",
            menus: [
              %{label: "File", items: [save, :separator, quit]},
              %{label: "Help", items: [Action.new!(id: :about, label: "About")]}
            ]
          )

        "clear_menu" ->
          Command.clear_menu(reply: "result")

        "set_tray" ->
          Command.set_tray(
            reply: "tray",
            icon: Application.fetch_env!(:live_view_native, :services_test_icon),
            tooltip: "Notes",
            items: menu_actions()
          )

        "clear_tray" ->
          Command.clear_tray(reply: "result")
      end

    command
  end
end

defmodule LiveViewNativeTest.UI.Services.Screen do
  @moduledoc false
  # The only screen of `LiveViewNativeTest.UI.Services.HostLive`.
  use LiveViewNative.UI.Screen, name: :services, title: "Services"

  alias LiveViewNativeTest.UI.Services

  @impl true
  def mount(_params, screen) do
    screen = assign(screen, Services.initial_assigns())

    {:ok,
     Enum.reduce(Services.mount_commands(), screen, &LiveViewNative.UI.Screen.command(&2, &1))}
  end

  @impl true
  def render(assigns), do: Services.tree(assigns)

  @impl true
  def handle_event(handler, event, screen) do
    {updates, commands} = Services.handle(handler, event, screen.assigns)
    screen = assign(screen, updates)
    {:noreply, Enum.reduce(commands, screen, &LiveViewNative.UI.Screen.command(&2, &1))}
  end
end

defmodule LiveViewNativeTest.UI.Services.HostLive do
  @moduledoc false
  use Phoenix.LiveView
  use LiveViewNative.UI.ScreenHost, screens: [LiveViewNativeTest.UI.Services.Screen]

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok, assign(socket, keymap: LiveViewNativeTest.UI.Services.keymap())}
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap

  # An app's own handle_info/2 keeps working next to the services hook.
  @impl Phoenix.LiveView
  def handle_info({:ping, pid}, socket) do
    send(pid, :pong)
    {:noreply, socket}
  end
end

defmodule LiveViewNativeTest.UI.Services.AppLive do
  @moduledoc false
  use Phoenix.LiveView
  use LiveViewNative.UI.App

  alias LiveViewNativeTest.UI.Services

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    socket = assign(socket, [keymap: Services.keymap()] ++ Services.initial_assigns())
    {:ok, Enum.reduce(Services.mount_commands(), socket, &LiveViewNative.UI.App.command(&2, &1))}
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap

  @impl LiveViewNative.UI.App
  def widget_tree(assigns), do: Services.tree(assigns)

  @impl Phoenix.LiveView
  def handle_event(handler, %LiveViewNative.UI.Event{} = event, socket) do
    {updates, commands} = Services.handle(handler, event, socket.assigns)
    socket = assign(socket, updates)
    {:noreply, Enum.reduce(commands, socket, &LiveViewNative.UI.App.command(&2, &1))}
  end

  # A raw client event never queues a command.
  def handle_event(_handler, _params, socket), do: {:noreply, socket}

  @impl Phoenix.LiveView
  def handle_info({:ping, pid}, socket) do
    send(pid, :pong)
    {:noreply, socket}
  end
end

# The example of the `LiveViewNative.UI.Services` moduledoc, copied as it is
# written there, so a test proves that the fallback status text is shown.
defmodule MyApp.Screens.Notes do
  @moduledoc false
  use LiveViewNative.UI.Screen, name: :notes, title: "Notes"

  alias LiveViewNative.UI.{Command, Event, Screen, Widget}

  @impl true
  def mount(_params, screen), do: {:ok, assign(screen, status: nil)}

  @impl true
  def render(assigns) do
    Widget.new("Column", [], [
      Widget.new("Button", id: "save", label: "Save", events: [on_press: "save"]),
      Widget.new("Snackbar",
        id: "status",
        message: assigns.status || "No status",
        open: assigns.status != nil,
        events: [on_dismiss: "hide_status"]
      )
    ])
  end

  @impl true
  def handle_event("save", _event, screen) do
    {:ok, notify} = Command.notify(id: "saved", title: "Notes saved", reply: "notified")
    {:noreply, Screen.command(screen, notify)}
  end

  def handle_event("notified", %Event{value: {:error, _}}, screen) do
    {:noreply, assign(screen, status: "Notes saved")}
  end

  def handle_event("notified", %Event{}, screen), do: {:noreply, screen}
  def handle_event("hide_status", _event, screen), do: {:noreply, assign(screen, status: nil)}
end

defmodule LiveViewNativeTest.UI.Services.ExampleHostLive do
  @moduledoc false
  use Phoenix.LiveView
  use LiveViewNative.UI.ScreenHost, screens: [MyApp.Screens.Notes]
end
