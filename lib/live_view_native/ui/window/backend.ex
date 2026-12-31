defmodule LiveViewNative.UI.Window.Backend do
  @moduledoc """
  The behaviour behind `LiveViewNative.UI.Window` (`docs/adr/R-039.md`, D7).

  A backend shows one native window with a WebView that loads `config.url`.
  The real backend is `LiveViewNative.UI.Window.WxBackend`; tests use a mock.
  Pick a backend with the `:backend` option of `LiveViewNative.UI.Window.open/1`
  or the `:window_backend` application env of `:live_view_native`.

  ## Contract

    * `c:open/1` returns only after the window is shown, or failed. When the
      returned handle is a pid, the `Window` process monitors it.
    * When the user closes the window, the backend sends
      `{:lvn_window_backend, handle, :closed}` to `config.owner` exactly once
      and removes the window from the screen.
    * `c:close/1` is idempotent and returns `:ok` for a handle that is
      already closed.
    * A backend never logs `config.url` and never returns it in an error,
      because it holds the desktop launch token.
    * A backend adds no keyboard shortcuts or accelerator tables of its own,
      so it cannot override app, system or screen reader shortcuts. It
      registers no menu bar or tray icon unless one is requested through
      `LiveViewNative.UI.Services` (`docs/adr/R-040.md`), and then through
      `LiveViewNative.UI.Desktop.Services.Backend`. It registers no
      accelerator table or hotkey of its own; menu shortcuts come only from
      a `set_menu` command (`docs/adr/R-064.md`).
  """

  @typedoc """
  The validated options given to `c:open/1`. `owner` is the
  `LiveViewNative.UI.Window` process, which receives the close message.
  """
  @type config :: %{
          url: String.t(),
          title: String.t(),
          size: {pos_integer(), pos_integer()},
          min_size: {pos_integer(), pos_integer()},
          resizable: boolean(),
          owner: pid()
        }

  @typedoc "Whatever the backend uses to find its window again."
  @type handle :: term()

  @doc "Opens and shows the window. Returns after it is shown or failed."
  @callback open(config()) :: {:ok, handle()} | {:error, term()}

  @doc "Sets the window title, which is also its accessible name."
  @callback set_title(handle(), String.t()) :: :ok | {:error, term()}

  @doc "Closes the window. Returns `:ok` also when it is already closed."
  @callback close(handle()) :: :ok
end
