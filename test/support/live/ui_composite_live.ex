# Fixtures for composite widgets in running apps (R-036). See
# `docs/adr/R-036.md`. All are mounted with `live_isolated/3`.

defmodule LiveViewNativeTest.UI.CompositeAppLive do
  @moduledoc false
  # Two `SettingRow`s written in `~LVN`: "wifi" with a description and the
  # keymap action "toggle_wifi", and "bt". The session can change the rows
  # (`"variant"`), and `{:observe, pid}` makes the view report every
  # handled event. The handle_info clauses change the keymap.
  use Phoenix.LiveView

  use LiveViewNative.UI.App,
    title: "Settings",
    widgets: [
      LiveViewNative.UI.Widgets.Column,
      LiveViewNative.UI.Widgets.Switch,
      LiveViewNative.UI.Widgets.Text,
      LiveViewNative.UI.TestComposites.SettingRow
    ]

  import LiveViewNative.Component, only: [sigil_LVN: 2]

  alias LiveViewNative.UI.{Action, Event}
  alias LiveViewNative.UI.Action.Keymap

  @impl Phoenix.LiveView
  def mount(_params, session, socket) do
    {:ok,
     assign(socket,
       wifi: false,
       bt: true,
       variant: Map.get(session, "variant", "default"),
       keymap: default_keymap(),
       observer: nil
     )}
  end

  @doc false
  def default_keymap do
    {:ok, keymap} =
      Keymap.new([
        Action.new!(id: :toggle_wifi, label: "Toggle Wi-Fi", hotkeys: %{web: "Ctrl+Shift+W"})
      ])

    keymap
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap

  @impl LiveViewNative.UI.App
  def widget_tree(%{variant: "disabled"} = assigns) do
    ~LVN"""
    <Column><SettingRow id="wifi" title="Wi-Fi" checked={@wifi} disabled={true} on_change="wifi" /></Column>
    """
  end

  def widget_tree(%{variant: "same_id"} = assigns) do
    ~LVN"""
    <Column><SettingRow id="wifi" title="Wi-Fi" checked={@wifi} /><SettingRow id="wifi" title="Bluetooth" checked={@bt} /></Column>
    """
  end

  def widget_tree(%{variant: "same_action"} = assigns) do
    ~LVN"""
    <Column><SettingRow id="wifi" title="Wi-Fi" checked={@wifi} action="toggle_wifi" on_change="wifi" /><SettingRow id="bt" title="Bluetooth" checked={@bt} action="toggle_wifi" on_change="bt" /></Column>
    """
  end

  def widget_tree(%{variant: "blank"} = assigns) do
    ~LVN"""
    <Column><SettingRow id="wifi" title="  " checked={@wifi} on_change="wifi" /></Column>
    """
  end

  def widget_tree(assigns) do
    ~LVN"""
    <Column><SettingRow id="wifi" title="Wi-Fi" description="Join known networks" checked={@wifi} action="toggle_wifi" on_change="wifi" /><SettingRow id="bt" title="Bluetooth" checked={@bt} on_change="bt" /></Column>
    """
  end

  @impl Phoenix.LiveView
  def handle_event("wifi", %Event{} = event, socket) do
    if pid = socket.assigns.observer, do: send(pid, {:lvn_event, "wifi", event})
    {:noreply, assign(socket, :wifi, event.value)}
  end

  def handle_event("bt", %Event{} = event, socket) do
    if pid = socket.assigns.observer, do: send(pid, {:lvn_event, "bt", event})
    {:noreply, assign(socket, :bt, event.value)}
  end

  @impl Phoenix.LiveView
  def handle_info({:observe, pid}, socket), do: {:noreply, assign(socket, :observer, pid)}

  def handle_info({:remap, id, hotkey}, socket) do
    {:ok, keymap} = Keymap.remap(socket.assigns.keymap, id, :web, hotkey)
    {:noreply, assign(socket, :keymap, keymap)}
  end

  def handle_info({:disable_hotkey, id}, socket) do
    {:ok, keymap} = Keymap.disable(socket.assigns.keymap, id, :web)
    {:noreply, assign(socket, :keymap, keymap)}
  end
end

defmodule LiveViewNativeTest.UI.CompositeStreamLive do
  @moduledoc false
  # A stream-mode `ListView` whose items are `SettingRow`s built by
  # `list_item/3`.
  use Phoenix.LiveView

  use LiveViewNative.UI.App,
    title: "Settings list",
    widgets: [
      LiveViewNative.UI.Widgets.Column,
      LiveViewNative.UI.Widgets.ListView,
      LiveViewNative.UI.Widgets.Switch,
      LiveViewNative.UI.Widgets.Text,
      LiveViewNative.UI.TestComposites.SettingRow
    ]

  alias LiveViewNative.UI.Widget

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok, stream(socket, :settings, [%{id: 1, title: "Wi-Fi", on: true}])}
  end

  @impl LiveViewNative.UI.App
  def widget_tree(_assigns) do
    Widget.new("ListView", id: "settings", label: "Settings", stream: "settings")
  end

  @impl LiveViewNative.UI.App
  def list_item("settings", setting, _assigns) do
    Widget.new("SettingRow",
      title: setting.title,
      description: "Join known networks",
      checked: setting.on
    )
  end
end

defmodule LiveViewNativeTest.UI.CompositeScreens do
  @moduledoc false
  # Screens for composites in a `ScreenHost` (R-036). :network is a
  # top-level `~LVN` screen with a `SettingRow`. :outer holds the child
  # manager :inner, whose :radio screen is a `~LVN` screen with a
  # `SettingRow`, so it is converted by `ScreenManager.render/1`.

  defmodule Network do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :network, title: "Network"

    import LiveViewNative.Component, only: [sigil_LVN: 2]

    @impl true
    def mount(_params, screen), do: {:ok, assign(screen, :wifi, false)}

    @impl true
    def render(assigns) do
      ~LVN"""
      <Column><SettingRow id="wifi" title="Wi-Fi" description="Join known networks" checked={@wifi} on_change="wifi" /></Column>
      """
    end

    @impl true
    def handle_event("wifi", event, screen) do
      notify({:screen_event, :network, event})
      {:noreply, assign(screen, :wifi, event.value)}
    end

    defp notify(message), do: send(hd(Process.get(:"$callers", [self()])), message)
  end

  defmodule Radio do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :radio, title: "Radio"

    import LiveViewNative.Component, only: [sigil_LVN: 2]

    @impl true
    def mount(_params, screen), do: {:ok, assign(screen, :wifi, false)}

    @impl true
    def render(assigns) do
      ~LVN"""
      <Column><SettingRow id="wifi" title="Wi-Fi" description="Join known networks" checked={@wifi} on_change="wifi" /></Column>
      """
    end

    @impl true
    def handle_event("wifi", event, screen) do
      send(hd(Process.get(:"$callers", [self()])), {:screen_event, :radio, event})
      {:noreply, assign(screen, :wifi, event.value)}
    end
  end

  defmodule Outer do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :outer, title: "Outer", children: [:inner]

    alias LiveViewNative.UI.{Screen, ScreenManager, Widget}

    @impl true
    def mount(params, screen) do
      {:ok, radio} = Screen.new(LiveViewNativeTest.UI.CompositeScreens.Radio, params)
      {:ok, assign(screen, :inner, ScreenManager.add(ScreenManager.new(), radio))}
    end

    @impl true
    def render(assigns) do
      Widget.new("Column", [], [
        Widget.new("Text", [id: "outer-title"], ["Outer"]),
        ScreenManager.render(assigns.inner)
      ])
    end

    @impl true
    def handle_event(_handler, event, screen) do
      send(hd(Process.get(:"$callers", [self()])), {:screen_event, :outer, event})
      {:noreply, screen}
    end
  end
end

defmodule LiveViewNativeTest.UI.CompositeHostLive do
  @moduledoc false
  # A `ScreenHost` whose only screen is `CompositeScreens.Network`.
  use Phoenix.LiveView

  use LiveViewNative.UI.ScreenHost,
    screens: [LiveViewNativeTest.UI.CompositeScreens.Network],
    widgets: [
      LiveViewNative.UI.Widgets.Column,
      LiveViewNative.UI.Widgets.Switch,
      LiveViewNative.UI.Widgets.Text,
      LiveViewNative.UI.TestComposites.SettingRow
    ]
end

defmodule LiveViewNativeTest.UI.CompositeNestedHostLive do
  @moduledoc false
  # A `ScreenHost` whose screen `CompositeScreens.Outer` holds a child
  # manager with the `~LVN` screen `CompositeScreens.Radio`.
  use Phoenix.LiveView

  use LiveViewNative.UI.ScreenHost,
    screens: [LiveViewNativeTest.UI.CompositeScreens.Outer],
    widgets: [
      LiveViewNative.UI.Widgets.Column,
      LiveViewNative.UI.Widgets.Switch,
      LiveViewNative.UI.Widgets.Text,
      LiveViewNative.UI.TestComposites.SettingRow
    ]
end
