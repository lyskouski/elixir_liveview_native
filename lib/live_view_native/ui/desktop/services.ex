defmodule LiveViewNative.UI.Desktop.Services do
  @moduledoc """
  Desktop services: runs `LiveViewNative.UI.Command`s in the window that
  `LiveViewNative.UI.Window` opened (`docs/adr/R-040.md`, D5).

  `LiveViewNative.UI.Services` calls this module on `:linux`, `:windows`
  and `:macos`. Apps never call it. It is a plain module with no process of
  its own:

    * it looks up the default window (`LiveViewNative.UI.Window`), passes
      that window's backend handle to the services backend, and lets the
      backend send results to the caller;
    * with no window running, every command answers
      `{:error, :unsupported}` and never crashes the caller;
    * a backend error or exception becomes `{:error, {:backend, reason}}`,
      with the desktop token and URL redacted;
    * one menu bar and one tray icon exist per window. The last
      `set_menu`/`set_tray` wins, and both are removed when the window
      closes;
    * menu and tray actions reach the backend as item maps
      `%{id, label, enabled, hotkey}`. A menu item's `hotkey` is its
      effective hotkey on the running platform (`menu_hotkey/3`, from the
      command's `keymap:` when given); a tray item's is always `nil`
      (`docs/adr/R-064.md`, D5).

  The backend is the `:desktop_services_backend` application env of
  `:live_view_native`, by default
  `LiveViewNative.UI.Desktop.Services.WxBackend`. See
  `LiveViewNative.UI.Desktop.Services.Backend` for the contract.

  ## Accessibility

  Menus, tray items, dialogs and notifications are native controls, so the
  platform exposes their roles, names (from `Action.label`, the tooltip
  and the dialog title) and disabled states (4.1.2). Every menu or tray
  action must also be on the screen (2.1.1), because the tray is missing on
  some desktops and native menus are missing on the Web and mobile. After
  every file dialog result, keyboard focus goes back to the WebView
  (2.4.3). Notifications never take focus (4.1.3). A menu item's native
  shortcut is the action's effective hotkey, the same one its `<kbd>` hint
  and `aria-keyshortcuts` show; turned-off, reserved and single-character
  hotkeys get none, and tray items never get one (2.1.4). No color or font
  is set (1.4.3, 1.4.4, 1.4.11).
  """

  alias LiveViewNative.UI.{Action, Command, Window}
  alias LiveViewNative.UI.Action.{Hotkey, Keymap, SystemShortcuts}
  alias LiveViewNative.UI.Desktop.Services.WxBackend

  @doc """
  Runs `command` in the default window. Results go to `pid` as
  `{:lvn_service, ref, result}`. Always returns `:ok`.
  """
  @spec run(Command.t(), {pid(), reference()}) :: :ok
  def run(%Command{} = command, {pid, ref} = reply) do
    case Window.__handle__(Window) do
      {:ok, handle, url} ->
        backend = backend()

        result =
          try do
            if command.kind == :set_tray and not supported_by?(backend, handle, :tray) do
              {:error, :unsupported}
            else
              call(backend, command, handle, reply)
            end
          catch
            kind, reason -> {:error, {kind, tag(reason)}}
          end

        case result do
          :ok -> :ok
          {:error, :unsupported} -> send(pid, {:lvn_service, ref, {:error, :unsupported}})
          {:error, reason} -> send_backend_error(pid, ref, reason, url)
          other -> send_backend_error(pid, ref, {:bad_return, tag(other)}, url)
        end

      :error ->
        send(pid, {:lvn_service, ref, {:error, :unsupported}})
    end

    :ok
  end

  @doc """
  Whether `service` can be used now: `false` with no window, otherwise the
  backend's answer. Never raises.
  """
  @spec supported?(atom()) :: boolean()
  def supported?(service) do
    case Window.__handle__(Window) do
      {:ok, handle, _url} -> supported_by?(backend(), handle, service)
      :error -> false
    end
  end

  @doc """
  Puts keyboard focus back on the WebView of the default window, after a
  file dialog. Does nothing when no window runs. Always returns `:ok`.
  """
  @spec restore_focus() :: :ok
  def restore_focus do
    case Window.__handle__(Window) do
      {:ok, handle, _url} ->
        try do
          backend().restore_focus(handle)
        catch
          _, _ -> :ok
        end

      :error ->
        :ok
    end

    :ok
  end

  @doc false
  # Called by `LiveViewNative.UI.Window` before it closes, so the menu bar
  # and the tray icon go away with the window. Errors are ignored.
  @spec window_closed(term()) :: :ok
  def window_closed(handle) do
    backend = backend()

    for fun <- [:clear_menu, :clear_tray] do
      try do
        apply(backend, fun, [handle])
      catch
        _, _ -> :ok
      end
    end

    :ok
  end

  @doc """
  The services backend: the `:desktop_services_backend` application env,
  or `LiveViewNative.UI.Desktop.Services.WxBackend`.
  """
  @spec backend() :: module()
  def backend,
    do: Application.get_env(:live_view_native, :desktop_services_backend, WxBackend)

  defp supported_by?(backend, handle, service) do
    backend.supported?(handle, service) == true
  catch
    _, _ -> false
  end

  defp call(backend, %Command{kind: kind, params: params}, handle, reply) do
    case kind do
      :open_file ->
        backend.open_file(handle, params, reply)

      :save_file ->
        backend.save_file(handle, params, reply)

      :notify ->
        backend.notify(handle, params, reply)

      :set_menu ->
        platform = Action.current_platform()
        keymap = Map.get(params, :keymap)

        menus =
          Enum.map(params.menus, fn menu ->
            %{label: menu.label, items: Enum.map(menu.items, &menu_item(&1, keymap, platform))}
          end)

        backend.set_menu(handle, menus, reply)

      :clear_menu ->
        backend.clear_menu(handle)

      :set_tray ->
        backend.set_tray(handle, %{params | items: Enum.map(params.items, &tray_item/1)}, reply)

      :clear_tray ->
        backend.clear_tray(handle)
    end
  end

  @doc """
  Returns the effective native shortcut of a menu action on `platform`, or
  `nil` (`docs/adr/R-064.md`, D5).

  With a keymap it is `Keymap.hotkey/3`, which is already `nil` for a
  turned-off hotkey or one that the OS or a screen reader owns. Without
  one it is `Action.hotkey/2`, `nil` when reserved. Either way it is `nil`
  for a single-character hotkey, because a native accelerator would fire
  while the user types in the WebView (WCAG 2.1.4).
  """
  @spec menu_hotkey(Action.t(), Keymap.t() | nil, Action.platform()) :: Hotkey.t() | nil
  def menu_hotkey(%Action{id: id} = action, keymap, platform) do
    hotkey =
      case keymap do
        %Keymap{} ->
          Keymap.hotkey(keymap, id, platform)

        nil ->
          case Action.hotkey(action, platform) do
            %Hotkey{} = hotkey ->
              if SystemShortcuts.reserved?(hotkey, platform, action: id), do: nil, else: hotkey

            nil ->
              nil
          end
      end

    if hotkey && Hotkey.single_character?(hotkey), do: nil, else: hotkey
  end

  defp menu_item(:separator, _keymap, _platform), do: :separator

  defp menu_item(%Action{} = action, keymap, platform) do
    %{
      id: action.id,
      label: action.label,
      enabled: action.enabled,
      hotkey: menu_hotkey(action, keymap, platform)
    }
  end

  # Tray menus are popups without accelerators.
  defp tray_item(:separator), do: :separator

  defp tray_item(%Action{} = action),
    do: %{id: action.id, label: action.label, enabled: action.enabled, hotkey: nil}

  defp send_backend_error(pid, ref, reason, url) do
    send(pid, {:lvn_service, ref, {:error, {:backend, Window.redact(reason, url)}}})
  end

  # Only the exception module or an atom: a message could hold the URL.
  defp tag(%module{__exception__: true}), do: module
  defp tag(reason) when is_atom(reason), do: reason
  defp tag({reason, _}) when is_atom(reason), do: reason
  defp tag(_), do: :error
end
