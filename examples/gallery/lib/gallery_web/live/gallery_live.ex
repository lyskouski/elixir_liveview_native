defmodule GalleryWeb.GalleryLive do
  @moduledoc """
  The widget gallery: an index screen and one screen per core widget,
  hosted with `LiveViewNative.UI.ScreenHost` and written once for every
  device, with no code of its own for any of them (docs/adr/R-037.md).

    * `GalleryWeb.Screens.Index` (`/gallery`) - one tile per widget,
      grouped as in the library README.
    * One screen per entry of `GalleryWeb.Catalog`, at `/gallery/<name>`,
      for example `/gallery/slider`. Each is a `Scaffold` with an `AppBar`,
      Back, and the widget in a short, realistic use.

  There is no screen transition, so switching between 65 screens is
  instant.

  ## Hotkeys

    * `Alt+Shift+ArrowLeft` goes back to the index (the `:back` action,
      `Back`). Plain `Alt+ArrowLeft` is left to the browser's own back key.
    * `Alt+Shift+D` runs the demo action of the `Button` screen (the
      `:demo` action, `Demo action`).

  Every hotkey has two modifiers, so none is a single-character shortcut
  and none fires while typing (WCAG 2.1.4). They are shown on the buttons
  and exposed with `aria-keyshortcuts`. They can be remapped or turned off
  by sending the view `{:remap_hotkey, id, hotkey}` or
  `{:disable_hotkey, id}`.
  """
  use Phoenix.LiveView

  use LiveViewNative.UI.ScreenHost,
    screens: [
      GalleryWeb.Screens.Index,
      GalleryWeb.Screens.Column,
      GalleryWeb.Screens.Row,
      GalleryWeb.Screens.Container,
      GalleryWeb.Screens.Padding,
      GalleryWeb.Screens.Center,
      GalleryWeb.Screens.Align,
      GalleryWeb.Screens.SizedBox,
      GalleryWeb.Screens.Spacer,
      GalleryWeb.Screens.Expanded,
      GalleryWeb.Screens.Flexible,
      GalleryWeb.Screens.Stack,
      GalleryWeb.Screens.Positioned,
      GalleryWeb.Screens.Wrap,
      GalleryWeb.Screens.ScrollView,
      GalleryWeb.Screens.ListView,
      GalleryWeb.Screens.GridView,
      GalleryWeb.Screens.Adaptive,
      GalleryWeb.Screens.AdaptiveLayout,
      GalleryWeb.Screens.SafeArea,
      GalleryWeb.Screens.Text,
      GalleryWeb.Screens.RichText,
      GalleryWeb.Screens.Span,
      GalleryWeb.Screens.Image,
      GalleryWeb.Screens.Icon,
      GalleryWeb.Screens.Button,
      GalleryWeb.Screens.ElevatedButton,
      GalleryWeb.Screens.TextButton,
      GalleryWeb.Screens.OutlinedButton,
      GalleryWeb.Screens.IconButton,
      GalleryWeb.Screens.FloatingActionButton,
      GalleryWeb.Screens.TextField,
      GalleryWeb.Screens.Checkbox,
      GalleryWeb.Screens.Switch,
      GalleryWeb.Screens.Radio,
      GalleryWeb.Screens.Slider,
      GalleryWeb.Screens.Dropdown,
      GalleryWeb.Screens.DropdownItem,
      GalleryWeb.Screens.DatePicker,
      GalleryWeb.Screens.Form,
      GalleryWeb.Screens.Scaffold,
      GalleryWeb.Screens.AppBar,
      GalleryWeb.Screens.TabBar,
      GalleryWeb.Screens.Tab,
      GalleryWeb.Screens.BottomNavigationBar,
      GalleryWeb.Screens.Drawer,
      GalleryWeb.Screens.NavigationItem,
      GalleryWeb.Screens.Dialog,
      GalleryWeb.Screens.DialogAction,
      GalleryWeb.Screens.BottomSheet,
      GalleryWeb.Screens.Snackbar,
      GalleryWeb.Screens.Tooltip,
      GalleryWeb.Screens.Card,
      GalleryWeb.Screens.ListTile,
      GalleryWeb.Screens.Divider,
      GalleryWeb.Screens.Chip,
      GalleryWeb.Screens.Badge,
      GalleryWeb.Screens.Avatar,
      GalleryWeb.Screens.LinearProgress,
      GalleryWeb.Screens.CircularProgress,
      GalleryWeb.Screens.AnimatedContainer,
      GalleryWeb.Screens.AnimatedOpacity,
      GalleryWeb.Screens.AnimatedSwitcher,
      GalleryWeb.Screens.GestureDetector,
      GalleryWeb.Screens.Theme
    ],
    path: "/gallery"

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
        Action.new!(id: :back, label: "Back", hotkeys: %{default: "Alt+Shift+ArrowLeft"}),
        Action.new!(id: :demo, label: "Demo action", hotkeys: %{default: "Alt+Shift+D"})
      ])

    keymap
  end

  @impl LiveViewNative.UI.App
  @doc "Returns the current keymap."
  @spec keymap(map()) :: Keymap.t()
  def keymap(assigns), do: assigns.keymap

  @impl Phoenix.LiveView
  @doc """
  Changes the keymap everywhere. An extension point for a settings screen,
  not a UI.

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
    Logger.warning("Gallery keymap not changed: #{inspect(error.reason)}")
    socket
  end
end
