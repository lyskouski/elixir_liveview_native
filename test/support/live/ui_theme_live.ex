defmodule LiveViewNativeTest.UI.ThemeAppLive do
  @moduledoc false
  # Not routed; mounted with `live_isolated/3` (R-029). The app theme is the
  # `:lvn_theme` assign, dark at mount. A settings Switch with a keymap
  # action switches it between dark and light in its on_change handler, the
  # way an app would. A nested "Theme" widget overrides the primary color.
  # `{:set_theme, value}` assigns any value, to test invalid assigns. See
  # docs/adr/R-029.md.
  use Phoenix.LiveView
  use LiveViewNative.UI.App, title: "Settings"

  alias LiveViewNative.UI.{Action, Event, Theme, Widget}
  alias LiveViewNative.UI.Action.Keymap

  @doc false
  def theme(brightness) do
    {:ok, theme} = Theme.new(brightness: brightness, spacing: %{m: 20})
    theme
  end

  @doc false
  def default_keymap do
    {:ok, keymap} =
      Keymap.new([Action.new!(id: :dark_mode, label: "Dark mode", hotkeys: %{web: "Ctrl+D"})])

    keymap
  end

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok, assign(socket, keymap: default_keymap(), dark: true, lvn_theme: theme(:dark))}
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap

  @impl LiveViewNative.UI.App
  def widget_tree(assigns) do
    Widget.new("Column", [spacing: :m], [
      Widget.new("Switch",
        id: "dark-mode",
        label: "Dark mode",
        checked: assigns.dark,
        action: "dark_mode",
        events: [on_change: "dark_mode"]
      ),
      Widget.new("Theme", [overrides: %{colors: %{light: %{primary: "#00507a"}}}], [
        Widget.new("Button", id: "save", label: "Save", events: [on_press: "save"])
      ])
    ])
  end

  @impl Phoenix.LiveView
  def handle_event("dark_mode", %Event{value: on?}, socket) do
    brightness = if on?, do: :dark, else: :light
    {:noreply, assign(socket, dark: on?, lvn_theme: theme(brightness))}
  end

  def handle_event(_handler, %Event{}, socket), do: {:noreply, socket}

  @impl Phoenix.LiveView
  def handle_info({:set_theme, value}, socket), do: {:noreply, assign(socket, :lvn_theme, value)}
end
