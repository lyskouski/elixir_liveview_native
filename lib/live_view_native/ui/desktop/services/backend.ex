defmodule LiveViewNative.UI.Desktop.Services.Backend do
  @moduledoc """
  The behaviour behind `LiveViewNative.UI.Desktop.Services`
  (`docs/adr/R-040.md`, D5).

  A services backend draws the native menu bar, tray icon, file dialogs
  and notifications of the window that `LiveViewNative.UI.Window` opened.
  `handle` is that window's backend handle. The real backend is
  `LiveViewNative.UI.Desktop.Services.WxBackend`; tests use a mock. Pick a
  backend with the `:desktop_services_backend` application env of
  `:live_view_native`.

  ## Contract

    * Callbacks return quickly with `:ok` or `{:error, reason}`. Results
      come later as `send(pid, {:lvn_service, ref, result})`, where
      `{pid, ref}` is the `reply` argument, with the result shapes of
      `LiveViewNative.UI.Services`. `{:error, :unsupported}` from a
      callback means the session has no such service.
    * A file dialog sends exactly one result: `{:ok, [path]}` (open, always
      a list), `{:ok, path}` (save) or `:cancel`.
    * A notification sends `:shown` once shown, then `:activated` or
      `:dismissed`.
    * A menu or tray sends `{:select, :menu | :tray, action_id}` for each
      selection, to the `reply` of the **latest** `c:set_menu/3` or
      `c:set_tray/3` only: one menu bar and one tray icon per window, and
      the last one wins.
    * Every item is a native control whose text is the item's `label`, and
      an item with `enabled: false` becomes a disabled item. There are no
      owner-drawn items, bitmaps, colors or fonts.
    * `&` in a label is escaped, so it never becomes a mnemonic and the
      accessible name equals the label.
    * An item with a non-nil `hotkey` gets exactly that native shortcut,
      shown by the platform next to the label. No other item gets one. The
      hotkey is resolved for the running platform and is never
      single-character or reserved by the OS or a screen reader
      (`LiveViewNative.UI.Desktop.Services` makes sure). There are no stock
      ids, no accelerator table and no global shortcut
      (`docs/adr/R-064.md`, D5). Tray items always have `hotkey: nil`.
    * Dialogs are modal to the window and parented to its frame.
      `c:restore_focus/1` puts keyboard focus back on the WebView.
    * A notification never moves focus and never raises the window.
    * A backend never logs paths, labels, texts or the window URL.

  ## Accessibility

  The rules of the contract above are the WCAG 2.1 AA rules of this item:
  native roles, names and states (1.3.1, 4.1.2), no keyboard trap and focus
  back on the page (2.1.2, 2.4.3), status messages that do not take focus
  (4.1.3), menu shortcuts that are the action's own remappable hotkey and
  are exposed apart from the name (2.1.4, 4.1.2), and the system theme for
  colors and text size (1.4.3, 1.4.4, 1.4.11).
  """

  alias LiveViewNative.UI.Action.Hotkey

  @typedoc "The window backend handle of the window that shows the services."
  @type handle :: LiveViewNative.UI.Window.Backend.handle()

  @typedoc "Where results go: `send(pid, {:lvn_service, ref, result})`."
  @type reply :: {pid(), reference()}

  @typedoc """
  One menu or tray item. `id` is the action id, reported back on
  selection; `hotkey` is the native shortcut, resolved for the running
  platform, or `nil` for none.
  """
  @type item :: %{id: atom(), label: String.t(), enabled: boolean(), hotkey: Hotkey.t() | nil}

  @typedoc "A menu of the menu bar."
  @type menu :: %{label: String.t(), items: [item() | :separator]}

  @doc "Whether `service` can be used in this window's session."
  @callback supported?(handle(), LiveViewNative.UI.Services.service()) :: boolean()

  @doc "Sets the menu bar, replacing any earlier one."
  @callback set_menu(handle(), [menu()], reply()) :: :ok | {:error, term()}

  @doc "Removes the menu bar. Returns `:ok` also when there is none."
  @callback clear_menu(handle()) :: :ok | {:error, term()}

  @doc "Shows the tray icon with its menu, replacing any earlier one."
  @callback set_tray(
              handle(),
              %{icon: Path.t(), tooltip: String.t(), items: [item() | :separator]},
              reply()
            ) :: :ok | {:error, term()}

  @doc "Removes the tray icon. Returns `:ok` also when there is none."
  @callback clear_tray(handle()) :: :ok | {:error, term()}

  @doc "Shows an open-file dialog, modal to the window."
  @callback open_file(
              handle(),
              %{title: String.t(), filters: list(), multiple: boolean()},
              reply()
            ) :: :ok | {:error, term()}

  @doc "Shows a save-file dialog, modal to the window."
  @callback save_file(
              handle(),
              %{title: String.t(), suggested_name: String.t() | nil, filters: list()},
              reply()
            ) :: :ok | {:error, term()}

  @doc "Posts a system notification without moving focus."
  @callback notify(handle(), %{title: String.t(), body: String.t() | nil}, reply()) ::
              :ok | {:error, term()}

  @doc "Puts keyboard focus back on the window's WebView."
  @callback restore_focus(handle()) :: :ok
end
