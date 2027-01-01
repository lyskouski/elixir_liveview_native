defmodule ScreensWeb.ScreensLive do
  @moduledoc """
  The screens example: log in, open a note from a list, go back. It hosts
  three screens with `LiveViewNative.UI.ScreenHost` and is written once,
  with no platform code (docs/adr/R-019.md).

    * `ScreensWeb.Screens.Login` (`/screens`) - a demo "Log in" button.
    * `ScreensWeb.Screens.Notes` (`/screens/notes`) - one button per note
      and "Log out".
    * `ScreensWeb.Screens.Note` (`/screens/note`) - the note handed over
      by the list, and "Back".

  Every navigation slides to the left over 300 ms, and "Back" slides to
  the right. The slide is turned off with `prefers-reduced-motion: reduce`
  by the library stylesheet.

  ## Hotkeys

    * `Alt+Shift+L` logs in (the `:log_in` action, `Log in as demo user`).
    * `Alt+Shift+O` logs out (the `:log_out` action, `Log out`).
    * `Alt+Shift+ArrowLeft` goes back from a note (the `:back` action,
      `Back`). Plain `Alt+ArrowLeft` is left to the browser's own back key.

  Every hotkey has a modifier, so none is a single-character shortcut
  (WCAG 2.1.4). They are shown on the buttons and exposed with
  `aria-keyshortcuts`. They can be remapped or turned off by sending the
  view `{:remap_hotkey, id, hotkey}` or `{:disable_hotkey, id}`.
  """
  use Phoenix.LiveView

  alias LiveViewNative.UI.Transition.SlideTransition

  use LiveViewNative.UI.ScreenHost,
    screens: [ScreensWeb.Screens.Login, ScreensWeb.Screens.Notes, ScreensWeb.Screens.Note],
    path: "/screens",
    transition: SlideTransition.new(direction: :left, duration: 300)

  require Logger

  alias LiveViewNative.UI.Action
  alias LiveViewNative.UI.Action.Keymap

  @impl Phoenix.LiveView
  @doc "Sets the default keymap."
  @spec mount(map(), map(), Phoenix.LiveView.Socket.t()) :: {:ok, Phoenix.LiveView.Socket.t()}
  def mount(_params, _session, socket) do
    {:ok, assign(socket, keymap: default_keymap())}
  end

  @doc "Returns the keymap the view starts with."
  @spec default_keymap() :: Keymap.t()
  def default_keymap do
    {:ok, keymap} =
      Keymap.new([
        Action.new!(id: :log_in, label: "Log in", hotkeys: %{default: "Alt+Shift+L"}),
        Action.new!(id: :log_out, label: "Log out", hotkeys: %{default: "Alt+Shift+O"}),
        Action.new!(id: :back, label: "Back", hotkeys: %{default: "Alt+Shift+ArrowLeft"})
      ])

    keymap
  end

  @impl LiveViewNative.UI.App
  @doc "Returns the current keymap."
  @spec keymap(map()) :: Keymap.t()
  def keymap(assigns), do: assigns.keymap

  @impl Phoenix.LiveView
  @doc """
  Changes the keymap on every platform. An extension point for a settings
  screen, not a UI.

    * `{:disable_hotkey, id}` turns off the hotkey of action `id`.
    * `{:remap_hotkey, id, hotkey}` sets the hotkey of action `id`, for
      example `"Alt+Shift+B"`.

  If the change is invalid, the old keymap is kept and a warning is logged.
  """
  @spec handle_info(
          {:disable_hotkey, atom()} | {:remap_hotkey, atom(), String.t()},
          Phoenix.LiveView.Socket.t()
        ) :: {:noreply, Phoenix.LiveView.Socket.t()}
  def handle_info({:disable_hotkey, id}, socket) do
    {:noreply, put_keymap(socket, Keymap.disable(socket.assigns.keymap, id, :all))}
  end

  def handle_info({:remap_hotkey, id, hotkey}, socket) do
    {:noreply, put_keymap(socket, Keymap.remap(socket.assigns.keymap, id, :all, hotkey))}
  end

  defp put_keymap(socket, {:ok, keymap}), do: assign(socket, :keymap, keymap)

  defp put_keymap(socket, {:error, error}) do
    Logger.warning("Screens keymap not changed: #{inspect(error.reason)}")
    socket
  end
end
