defmodule HotReloadFixture.HostLive do
  @moduledoc false
  use Phoenix.LiveView

  use LiveViewNative.UI.ScreenHost,
    screens: [HotReloadFixture.First, HotReloadFixture.Second, HotReloadFixture.Extra]

  alias LiveViewNative.UI.Action
  alias LiveViewNative.UI.Action.Keymap

  @impl true
  def mount(_params, _session, socket) do
    {:ok, keymap} =
      Keymap.new([Action.new!(id: :next, label: "Next", hotkeys: %{default: "Alt+Shift+N"})])

    {:ok, assign(socket, keymap: keymap)}
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap
end
