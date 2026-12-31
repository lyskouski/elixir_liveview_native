defmodule LiveViewNative.UI.Desktop.Services.WxBackend do
  @moduledoc """
  The default `LiveViewNative.UI.Desktop.Services.Backend`: native menus, a
  tray icon, file dialogs and notifications with OTP `:wx`
  (`docs/adr/R-040.md`, D7).

  `handle` is the pid of the frame process of
  `LiveViewNative.UI.Window.WxBackend`. wx objects belong to the process
  that created them, so every callback sends its request to that process,
  which runs it in `in_frame/4` and delivers wx events to `handle_event/3`.

    * **Menus:** a `wxMenuBar` with one `wxMenu` per menu. Each action is a
      plain text item with an id from `:wx_misc.newId/0`, so no stock id
      brings its own shortcut. A disabled action is a disabled item.
    * **Tray:** a `wxTaskBarIcon` whose tooltip is its accessible name and
      whose popup menu is built from the items in the same way.
    * **File dialogs:** a `wxFileDialog` parented to the frame and modal to
      it. Its title is the accessible name.
    * **Notifications:** a `wxNotificationMessage`, which the system shows
      and announces without moving focus.

  Labels escape `&` as `&&`, so wx never turns a character into a mnemonic
  and the accessible name equals the label. A menu bar item whose `hotkey`
  is set gets the label `escape(label) <> "\\t" <> accelerator`, so wx
  registers exactly that native shortcut, draws it next to the label in
  the system theme and exposes it to screen readers apart from the name
  (`docs/adr/R-064.md`, D6). No other item gets a `\\t` suffix, tray items
  never do, and there is no accelerator table. No colors, fonts or bitmaps
  are set. Paths, labels and texts are never logged.

  All `:wx` modules are called only at run time, so the project compiles on
  an OTP build without `:wx`.

  ## Accessibility

  Native controls only, so the platform exposes the `menubar`, `menu` and
  `menuitem` roles, the names and the disabled states (1.3.1, 4.1.2).
  Dialogs are modal to the frame and close with Escape, and focus goes
  back to the WebView after each one (2.1.2, 2.4.3). Notifications never
  call `setFocus`, raise the window or request attention (4.1.3). The only
  shortcuts are the menu items' own hotkeys, which the user can remap and
  turn off (2.1.4), and the system theme gives the label and the shortcut
  text their contrast (1.4.3, 1.4.4, 1.4.11).
  """

  @behaviour LiveViewNative.UI.Desktop.Services.Backend

  import Bitwise

  # Values of wx.hrl (wxWidgets 3.x).
  @wx_id_ok 5100
  @wx_fd_open 0x0001
  @wx_fd_save 0x0002
  @wx_fd_overwrite_prompt 0x0004
  @wx_fd_file_must_exist 0x0010
  @timeout 5_000

  @doc false
  # The state the frame process keeps for the services.
  @spec initial_state() :: map()
  def initial_state,
    do: %{menu: nil, tray: nil, items: %{}, notifications: %{}, menu_connected: false}

  # -- callbacks, run in the caller ------------------------------------------------

  @impl true
  @doc "Asks the frame process whether `service` can be used."
  @spec supported?(pid(), atom()) :: boolean()
  def supported?(pid, service), do: call(pid, :supported?, [service]) == true

  @impl true
  @doc """
  Sets the frame's menu bar. Each item with a `hotkey` gets it as a native
  shortcut, written for the running platform
  (`LiveViewNative.UI.Action.current_platform/0`).
  """
  @spec set_menu(pid(), list(), {pid(), reference()}) :: :ok | {:error, term()}
  def set_menu(pid, menus, reply) do
    call(pid, :set_menu, [menus, reply, LiveViewNative.UI.Action.current_platform()])
  end

  @impl true
  @doc "Removes the frame's menu bar."
  @spec clear_menu(term()) :: :ok | {:error, term()}
  def clear_menu(pid), do: call(pid, :clear_menu, [])

  @impl true
  @doc "Shows the tray icon."
  @spec set_tray(pid(), map(), {pid(), reference()}) :: :ok | {:error, term()}
  def set_tray(pid, tray, reply), do: call(pid, :set_tray, [tray, reply])

  @impl true
  @doc "Removes the tray icon."
  @spec clear_tray(term()) :: :ok | {:error, term()}
  def clear_tray(pid), do: call(pid, :clear_tray, [])

  @impl true
  @doc "Shows an open-file dialog once the frame process is free."
  @spec open_file(pid(), map(), {pid(), reference()}) :: :ok | {:error, term()}
  def open_file(pid, params, reply), do: call(pid, :open_file, [params, reply])

  @impl true
  @doc "Shows a save-file dialog once the frame process is free."
  @spec save_file(pid(), map(), {pid(), reference()}) :: :ok | {:error, term()}
  def save_file(pid, params, reply), do: call(pid, :save_file, [params, reply])

  @impl true
  @doc "Posts a notification."
  @spec notify(pid(), map(), {pid(), reference()}) :: :ok | {:error, term()}
  def notify(pid, params, reply), do: call(pid, :notify, [params, reply])

  @impl true
  @doc "Gives the WebView keyboard focus."
  @spec restore_focus(term()) :: :ok
  def restore_focus(pid) do
    _ = call(pid, :restore_focus, [])
    :ok
  end

  defp call(pid, op, args) when is_pid(pid) do
    ref = Process.monitor(pid)
    send(pid, {:lvn_wx, {self(), ref}, {:services, op, args}})

    receive do
      {^ref, reply} ->
        Process.demonitor(ref, [:flush])
        reply

      {:DOWN, ^ref, :process, _, _} ->
        {:error, :closed}
    after
      @timeout ->
        Process.demonitor(ref, [:flush])
        {:error, :timeout}
    end
  end

  defp call(_handle, _op, _args), do: {:error, :closed}

  # -- in the frame process ----------------------------------------------------------

  @doc false
  # Runs one request in the frame process. `ctx` holds the `frame` and the
  # `webview`. Returns `{reply, state}`.
  @spec in_frame(atom(), list(), map(), map()) :: {term(), map()}
  def in_frame(:supported?, [service], _ctx, state), do: {service_available?(service), state}

  def in_frame(:set_menu, [menus, reply, platform], ctx, state) do
    state = drop_items(state, :menu)
    bar = :wxMenuBar.new()

    {items, _} =
      Enum.reduce(menus, {state.items, nil}, fn menu, {items, _} ->
        {wx_menu, items} = build_menu(menu.items, {:menu, platform}, reply, items)
        true = :wxMenuBar.append(bar, wx_menu, escape(menu.label))
        {items, nil}
      end)

    old = state.menu
    :wxFrame.setMenuBar(ctx.frame, bar)
    if old, do: destroy_quietly(:wxMenuBar, old)

    unless state.menu_connected do
      :ok = :wxEvtHandler.connect(ctx.frame, :command_menu_selected)
    end

    {:ok, %{state | menu: bar, items: items, menu_connected: true}}
  end

  def in_frame(:clear_menu, [], ctx, state) do
    state = drop_items(state, :menu)

    case state.menu do
      nil ->
        {:ok, state}

      bar ->
        detach_menu_bar(ctx.frame)
        destroy_quietly(:wxMenuBar, bar)
        {:ok, %{state | menu: nil}}
    end
  end

  def in_frame(:set_tray, [tray, reply], _ctx, state) do
    if service_available?(:tray) do
      state = remove_tray(state)
      {entries, items} = menu_entries(tray.items, :tray, reply, state.items)
      task_bar = :wxTaskBarIcon.new(createPopupMenu: fn -> popup_menu(entries) end)
      :ok = :wxEvtHandler.connect(task_bar, :command_menu_selected)
      icon = :wxIcon.new(String.to_charlist(tray.icon))
      shown = :wxTaskBarIcon.setIcon(task_bar, icon, tooltip: tray.tooltip)
      :wxIcon.destroy(icon)

      if shown do
        {:ok, %{state | tray: task_bar, items: items}}
      else
        destroy_quietly(:wxTaskBarIcon, task_bar)
        {{:error, :not_shown}, state}
      end
    else
      {{:error, :unsupported}, state}
    end
  end

  def in_frame(:clear_tray, [], _ctx, state), do: {:ok, remove_tray(state)}

  def in_frame(kind, [params, reply], _ctx, state) when kind in [:open_file, :save_file] do
    # The caller gets `:ok` at once. The modal dialog runs from the frame
    # process's own mailbox, so the caller never waits for the user.
    send(self(), {:lvn_wx_services, {:dialog, kind, params, reply}})
    {:ok, state}
  end

  def in_frame(:notify, [params, reply], ctx, state) do
    notification =
      :wxNotificationMessage.new(params.title, message: params.body || "", parent: ctx.frame)

    :ok = :wxEvtHandler.connect(notification, :notification_message_click)
    :ok = :wxEvtHandler.connect(notification, :notification_message_dismissed)

    if :wxNotificationMessage.show(notification) do
      send_result(reply, :shown)
      {:ok, put_in(state.notifications[ref_of(notification)], {notification, reply})}
    else
      destroy_quietly(:wxNotificationMessage, notification)
      {{:error, :not_shown}, state}
    end
  end

  def in_frame(:restore_focus, [], ctx, state) do
    :wxWindow.setFocus(ctx.webview)
    {:ok, state}
  end

  def in_frame(_op, _args, _ctx, state), do: {{:error, :unknown_request}, state}

  @doc false
  # Messages the frame process sent to itself, such as a dialog to show.
  @spec handle_message(term(), map(), map()) :: map()
  def handle_message({:dialog, kind, params, reply}, ctx, state) do
    dialog = build_file_dialog(ctx.frame, Map.put(params, :kind, kind))

    result =
      try do
        if :wxDialog.showModal(dialog) == @wx_id_ok do
          case kind do
            :open_file -> {:ok, Enum.map(:wxFileDialog.getPaths(dialog), &to_string/1)}
            :save_file -> {:ok, to_string(:wxFileDialog.getPath(dialog))}
          end
        else
          :cancel
        end
      after
        destroy_quietly(:wxFileDialog, dialog)
      end

    send_result(reply, result)
    state
  end

  def handle_message(_message, _ctx, state), do: state

  @doc false
  # A wx event the window loop does not handle itself.
  @spec handle_event(tuple(), map(), map()) :: map()
  def handle_event(
        {:wx, id, _obj, _data, {:wxCommand, :command_menu_selected, _, _, _}},
        _ctx,
        state
      ) do
    case Map.fetch(state.items, id) do
      {:ok, {source, action_id, reply}} -> send_result(reply, {:select, source, action_id})
      :error -> :ok
    end

    state
  end

  def handle_event({:wx, _id, obj, _data, {:wxCommand, type, _, _, _}}, _ctx, state)
      when type in [:notification_message_click, :notification_message_dismissed] do
    case Map.pop(state.notifications, ref_of(obj)) do
      {{notification, reply}, notifications} ->
        result = if type == :notification_message_click, do: :activated, else: :dismissed
        send_result(reply, result)
        destroy_quietly(:wxNotificationMessage, notification)
        %{state | notifications: notifications}

      {nil, _} ->
        state
    end
  end

  def handle_event(_event, _ctx, state), do: state

  @doc false
  # Removes the tray icon before the frame is destroyed.
  @spec destroy(map() | nil) :: :ok
  def destroy(%{} = state) do
    _ = remove_tray(state)
    :ok
  end

  def destroy(_state), do: :ok

  @doc false
  # Builds the file dialog of `params` with `parent` as its parent, without
  # showing it. Used by `handle_message/3` and by the :wx tests.
  @spec build_file_dialog(term(), map()) :: term()
  def build_file_dialog(parent, params) do
    style =
      case params.kind do
        :open_file ->
          multiple = if params[:multiple], do: :wxe_util.get_const(:wxFD_MULTIPLE), else: 0
          @wx_fd_open ||| @wx_fd_file_must_exist ||| multiple

        :save_file ->
          @wx_fd_save ||| @wx_fd_overwrite_prompt
      end

    opts = [message: params.title, wildCard: wildcard(params[:filters] || []), style: style]
    opts = if name = params[:suggested_name], do: opts ++ [defaultFile: name], else: opts
    :wxFileDialog.new(parent, opts)
  end

  @doc false
  # The wx wildcard string of the filters: "Text (*.txt;*.md)|*.txt;*.md".
  @spec wildcard([%{label: String.t(), extensions: [String.t()]}]) :: String.t()
  def wildcard([]), do: "*"

  def wildcard(filters) do
    Enum.map_join(filters, "|", fn %{label: label, extensions: extensions} ->
      patterns = Enum.map_join(extensions, ";", &("*." <> &1))
      "#{label} (#{patterns})|#{patterns}"
    end)
  end

  @doc false
  # A label as wx stores it: `&` becomes `&&`, so it is not a mnemonic.
  @spec escape(String.t()) :: String.t()
  def escape(label), do: String.replace(label, "&", "&&")

  @doc false
  # Whether the tray can be used. OTP's :wx binds
  # `wxTaskBarIcon::IsAvailable()` only in some releases. Where it is
  # missing, Linux reports no tray, because a GNOME session without a
  # status-notifier host shows none, and Windows and macOS always have one.
  @spec tray_available?() :: boolean()
  def tray_available? do
    # `function_exported?/3` does not load the module, so load it first, or
    # a not yet loaded `:wxTaskBarIcon` would look like a missing binding.
    if Code.ensure_loaded?(:wxTaskBarIcon) and
         function_exported?(:wxTaskBarIcon, :isAvailable, 0) do
      apply(:wxTaskBarIcon, :isAvailable, []) == true
    else
      :os.type() != {:unix, :linux}
    end
  catch
    _, _ -> false
  end

  defp service_available?(:tray), do: tray_available?()

  defp service_available?(service) when service in [:menu, :open_file, :save_file, :notify],
    do: true

  defp service_available?(_service), do: false

  # Builds a wxMenu for `entries` and records each item's id.
  defp build_menu(entries, source, reply, items) do
    {entries, items} = menu_entries(entries, source, reply, items)
    {popup_menu(entries), items}
  end

  # Gives every item a fresh id: `{[{id, label, enabled} | :separator],
  # items}`. A menu bar item with a `hotkey` gets `\t<accelerator>` after
  # its label, from which wx registers the native shortcut and draws it
  # (docs/adr/R-064.md, D6). Tray items never get one.
  defp menu_entries(entries, source, reply, items) do
    {source, platform} =
      case source do
        {:menu, platform} -> {:menu, platform}
        :tray -> {:tray, nil}
      end

    Enum.map_reduce(entries, items, fn
      :separator, items ->
        {:separator, items}

      %{id: action_id, label: label, enabled: enabled} = item, items ->
        id = :wx_misc.newId()

        text =
          case {source, Map.get(item, :hotkey)} do
            {:menu, %LiveViewNative.UI.Action.Hotkey{} = hotkey} ->
              escape(label) <> "\t" <> accelerator(hotkey, platform)

            _none ->
              escape(label)
          end

        {{id, text, enabled}, Map.put(items, id, {source, action_id, reply})}
    end)
  end

  @wx_key_names %{
    "ArrowLeft" => "Left",
    "ArrowRight" => "Right",
    "ArrowUp" => "Up",
    "ArrowDown" => "Down",
    "PageUp" => "PgUp",
    "PageDown" => "PgDn",
    "Delete" => "Del",
    "Backspace" => "Back",
    "Escape" => "Esc",
    "Insert" => "Ins"
  }

  @doc false
  # The wx accelerator text of a resolved hotkey on `platform`, the part
  # after `\t` in a menu label (docs/adr/R-064.md, D6). On wxOSX `Ctrl` is
  # the Command key and `RawCtrl` the Control key. Pure: no wx call. An
  # unresolved hotkey is an ArgumentError, and so is `:meta` on `:windows`
  # and `:linux`, which SystemShortcuts reserves so it never gets here.
  @spec accelerator(LiveViewNative.UI.Action.Hotkey.t(), atom()) :: String.t()
  def accelerator(
        %LiveViewNative.UI.Action.Hotkey{modifiers: modifiers, key: key} = hotkey,
        platform
      ) do
    unless LiveViewNative.UI.Action.Hotkey.resolved?(hotkey) do
      raise ArgumentError, "accelerator/2 needs a resolved hotkey, see Hotkey.resolve/2"
    end

    names =
      if platform == :macos do
        for {mod, name} <- [meta: "Ctrl", ctrl: "RawCtrl", alt: "Alt", shift: "Shift"],
            mod in modifiers,
            do: name
      else
        if :meta in modifiers do
          raise ArgumentError,
                "the Win or Super key cannot be a menu shortcut on #{inspect(platform)}"
        end

        for {mod, name} <- [ctrl: "Ctrl", alt: "Alt", shift: "Shift"], mod in modifiers, do: name
      end

    Enum.join(names ++ [Map.get(@wx_key_names, key, key)], "+")
  end

  defp popup_menu(entries) do
    menu = :wxMenu.new()

    Enum.each(entries, fn
      :separator ->
        _ = :wxMenu.appendSeparator(menu)

      {id, label, enabled} ->
        item = :wxMenu.append(menu, id, label)
        :wxMenuItem.enable(item, enable: enabled)
    end)

    menu
  end

  defp drop_items(state, source) do
    items = for {id, {s, _, _} = entry} <- state.items, s != source, into: %{}, do: {id, entry}
    %{state | items: items}
  end

  defp remove_tray(%{tray: nil} = state), do: drop_items(state, :tray)

  defp remove_tray(%{tray: tray} = state) do
    try do
      :wxTaskBarIcon.removeIcon(tray)
    catch
      _, _ -> :ok
    end

    destroy_quietly(:wxTaskBarIcon, tray)
    drop_items(%{state | tray: nil}, :tray)
  end

  # wx binds no `wxFrame::DetachMenuBar`. `setMenuBar` with a null bar
  # removes it on every port; if this wx build rejects the null bar, an
  # empty bar is set instead, so no menu is left behind.
  defp detach_menu_bar(frame) do
    :wxFrame.setMenuBar(frame, :wx.null())
  catch
    _, _ -> :wxFrame.setMenuBar(frame, :wxMenuBar.new())
  end

  defp destroy_quietly(module, object) do
    module.destroy(object)
  catch
    _, _ -> :ok
  end

  defp send_result({pid, ref}, result), do: send(pid, {:lvn_service, ref, result})

  # The numeric reference of a wx object, to match an event's `obj`.
  defp ref_of(object) when is_tuple(object), do: elem(object, 1)
end
