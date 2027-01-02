defmodule LiveViewNative.UI.Desktop.Services.WxBackendTest do
  # R-040 (docs/adr/R-040.md, D7): the real :wx services backend in a real
  # R-039 window. Excluded by test/test_helper.exs when :wx, :wxWebView or a
  # display is missing; run with `mix test --only wx` (on Linux CI under
  # `xvfb-run`). Not async: it writes the application env, opens ports and
  # uses the default window name.
  #
  # wx is called through apply/3, so this file compiles without warnings on
  # an OTP build without :wx.
  use ExUnit.Case, async: false

  alias LiveViewNative.UI.{Action, Command, Desktop, Window}
  alias LiveViewNative.UI.Action.{Hotkey, Keymap}
  alias LiveViewNative.UI.Desktop.Services, as: DesktopServices
  alias LiveViewNative.UI.Desktop.Services.WxBackend
  alias LiveViewNativeTest.DesktopEndpoint

  @moduletag :wx
  @moduletag :capture_log

  # Set by test/test_helper.exs when :wx, :wxWebView or a display is missing.
  case :application.get_env(:live_view_native, :wx_skip_reason) do
    {:ok, reason} when is_binary(reason) -> @moduletag skip: reason
    _ -> :ok
  end

  @base_config [
    secret_key_base: String.duplicate("desktop-secret-", 5),
    live_view: [signing_salt: "desktopLiveSalt1"],
    render_errors: [formats: [html: LiveViewNativeTest.DesktopErrorHTML], layout: false],
    http: [ip: {127, 0, 0, 1}, port: 4999],
    url: [host: "example.com", port: 443, scheme: "https", path: "/"]
  ]

  @env_keys [
    :project,
    :target,
    :desktop_test_pid,
    :window_backend,
    :window_available?,
    :desktop_services_backend,
    DesktopEndpoint
  ]

  # wxWidgets' stock ids, which bring their own accelerators.
  @stock_ids 4999..5999

  setup do
    previous = for key <- @env_keys, do: {key, Application.fetch_env(:live_view_native, key)}

    on_exit(fn ->
      for {key, value} <- previous do
        case value do
          {:ok, value} -> Application.put_env(:live_view_native, key, value)
          :error -> Application.delete_env(:live_view_native, key)
        end
      end
    end)

    for key <- [:window_backend, :window_available?, :desktop_services_backend],
        do: Application.delete_env(:live_view_native, key)

    Application.put_env(:live_view_native, :target, :linux)
    Application.put_env(:live_view_native, DesktopEndpoint, @base_config)
    Application.put_env(:live_view_native, :desktop_test_pid, self())

    Application.put_env(:live_view_native, :project,
      app: :services_wx_test,
      name: "Services Wx Test",
      id: "dev.phexalia.serviceswx",
      version: "0.1.0",
      icon: "assets/icon.svg",
      start: "/desk",
      router: LiveViewNativeTest.DesktopRouter,
      permissions: []
    )

    name = :"lvn_wx_services_desktop_#{System.unique_integer([:positive])}"
    {:ok, desktop} = Desktop.start(endpoint: DesktopEndpoint, start: "/desk", name: name)
    on_exit(fn -> Desktop.stop(name) end)
    start_supervised!(DesktopEndpoint)

    # The default name: Desktop.Services looks the window up by it.
    {:ok, window} = Window.open(url: desktop)
    on_exit(fn -> Window.close(window) end)

    handle = :sys.get_state(window.pid).handle
    %{env: env, frame: frame, webview: webview} = Window.WxBackend.info(handle)
    :ok = wx(:wx, :set_env, [env])

    {:ok, window: window, handle: handle, frame: frame, webview: webview}
  end

  defp wx(module, fun, args), do: apply(module, fun, args)

  defp same?(a, b), do: elem(a, 1) == elem(b, 1)

  defp reply, do: {self(), make_ref()}

  defp menus do
    [
      %{
        label: "File",
        items: [
          Action.new!(id: :save, label: "Save & Close"),
          :separator,
          Action.new!(id: :quit, label: "Quit", enabled: false)
        ]
      },
      %{label: "Help", items: [Action.new!(id: :about, label: "About")]}
    ]
  end

  defp items(bar, index) do
    menu = wx(:wxMenuBar, :getMenu, [bar, index])
    wx(:wxMenu, :getMenuItems, [menu])
  end

  test "T1: set_menu builds a native menu bar with the labels in order and disabled items (4.1.2)",
       ctx do
    assert WxBackend.set_menu(ctx.handle, menus(), reply()) == :ok

    bar = wx(:wxFrame, :getMenuBar, [ctx.frame])
    refute wx(:wx, :is_null, [bar])
    assert wx(:wxMenuBar, :getMenuCount, [bar]) == 2
    assert to_string(wx(:wxMenuBar, :getMenuLabelText, [bar, 0])) == "File"
    assert to_string(wx(:wxMenuBar, :getMenuLabelText, [bar, 1])) == "Help"

    [save, separator, quit] = items(bar, 0)
    assert to_string(wx(:wxMenuItem, :getItemLabelText, [save])) == "Save & Close"
    assert wx(:wxMenuItem, :isSeparator, [separator])
    assert to_string(wx(:wxMenuItem, :getItemLabelText, [quit])) == "Quit"
    assert wx(:wxMenuItem, :isEnabled, [save])
    refute wx(:wxMenuItem, :isEnabled, [quit])

    [about] = items(bar, 1)
    assert to_string(wx(:wxMenuItem, :getItemLabelText, [about])) == "About"
  end

  test "T2: & is stored as && and reads back as the label, so the accessible name equals it",
       ctx do
    :ok = WxBackend.set_menu(ctx.handle, menus(), reply())
    [save | _] = items(wx(:wxFrame, :getMenuBar, [ctx.frame]), 0)

    assert to_string(wx(:wxMenuItem, :getItemLabel, [save])) == "Save && Close"
    assert to_string(wx(:wxMenuItem, :getItemLabelText, [save])) == "Save & Close"
  end

  test "T3: no shortcut suffix, no stock id and no accelerator table (2.1.4)", ctx do
    :ok = WxBackend.set_menu(ctx.handle, menus(), reply())
    bar = wx(:wxFrame, :getMenuBar, [ctx.frame])

    for index <- 0..1, item <- items(bar, index), not wx(:wxMenuItem, :isSeparator, [item]) do
      refute to_string(wx(:wxMenuItem, :getItemLabel, [item])) =~ "\t"
      refute wx(:wxMenuItem, :getId, [item]) in @stock_ids
    end

    table = wx(:wxWindow, :getAcceleratorTable, [ctx.frame])
    assert wx(:wx, :is_null, [table]) or not wx(:wxAcceleratorTable, :isOk, [table])
  end

  # R-064 (docs/adr/R-064.md, D6). OTP's :wx binds neither
  # wxMenuItem::GetAccel nor wxAcceleratorEntry::FromString, so the
  # accelerator is checked through the label: wx keeps the "\t<accel>"
  # suffix only when its accelerator parser accepted it ("Open\tCtrl+Foo"
  # reads back as "Open"), and registers the shortcut from that parse.
  defp host_platform do
    case :os.type() do
      {:win32, _} -> :windows
      {:unix, :darwin} -> :macos
      _ -> :linux
    end
  end

  defp entry(id, label, hotkey, enabled \\ true),
    do: %{id: id, label: label, enabled: enabled, hotkey: hotkey}

  defp label(item), do: to_string(wx(:wxMenuItem, :getItemLabel, [item]))
  defp label_text(item), do: to_string(wx(:wxMenuItem, :getItemLabelText, [item]))

  test "R-064 W1: an item with a hotkey ends in \\tCtrl+O and its name is the label (4.1.2, 2.1.4)",
       ctx do
    platform = host_platform()
    Application.put_env(:live_view_native, :target, platform)
    open = Hotkey.resolve!(Hotkey.parse!("Mod+O"), platform)

    menus = [
      %{
        label: "File",
        items: [
          entry(:open, "Open", open),
          :separator,
          entry(:save, "Save & Close", nil),
          entry(:quit, "Quit", nil, false)
        ]
      }
    ]

    assert WxBackend.set_menu(ctx.handle, menus, reply()) == :ok
    [open_item, _separator, save, quit] = items(wx(:wxFrame, :getMenuBar, [ctx.frame]), 0)

    # wx accepted the accelerator: the suffix is kept. On macOS "Ctrl" is
    # the Command key, so the same text means ⌘O there.
    assert label(open_item) == "Open\tCtrl+O"
    assert String.ends_with?(label(open_item), "\tCtrl+O")
    assert label_text(open_item) == "Open"
    refute wx(:wxMenuItem, :getId, [open_item]) in @stock_ids

    # Items without a hotkey get no suffix; & still reads back as the label.
    for item <- [save, quit], do: refute(label(item) =~ "\t")
    assert label(save) == "Save && Close"
    assert label_text(save) == "Save & Close"
    refute wx(:wxMenuItem, :isEnabled, [quit])

    # Still no accelerator table: wx registers menu shortcuts itself.
    table = wx(:wxWindow, :getAcceleratorTable, [ctx.frame])
    assert wx(:wx, :is_null, [table]) or not wx(:wxAcceleratorTable, :isOk, [table])
  end

  test "R-064 W2: set_menu with a keymap through Desktop.Services draws each effective hotkey",
       ctx do
    platform = host_platform()
    Application.put_env(:live_view_native, :target, platform)
    keymap = LiveViewNativeTest.UI.HotkeyMenu.keymap()
    actions = Keymap.actions(keymap)

    {:ok, command} =
      Command.set_menu(reply: "menu", keymap: keymap, menus: [%{label: "File", items: actions}])

    ref = make_ref()
    assert DesktopServices.run(command, {self(), ref}) == :ok
    refute_receive {:lvn_service, ^ref, _}, 200

    wx_items = items(wx(:wxFrame, :getMenuBar, [ctx.frame]), 0)
    assert length(wx_items) == length(actions)

    for {action, item} <- Enum.zip(actions, wx_items) do
      assert label_text(item) == action.label

      case DesktopServices.menu_hotkey(action, keymap, platform) do
        nil ->
          refute label(item) =~ "\t", "#{action.id}"

        hotkey ->
          assert label(item) == action.label <> "\t" <> WxBackend.accelerator(hotkey, platform),
                 "#{action.id}"
      end
    end

    open = Enum.at(wx_items, 0)
    assert label(open) == "Open\tCtrl+O"
  end

  test "R-064 W3: wx accepts the accelerator of every key with the primary modifier", ctx do
    platform = host_platform()
    # WxBackend.set_menu/3 writes the accelerator for current_platform/0, so
    # the target must be the host, as in W1 and W2. Without it the setup's
    # :linux target meets the :meta hotkeys resolved for :macos.
    Application.put_env(:live_view_native, :target, platform)
    assert LiveViewNative.UI.Action.current_platform() == platform

    # Every Mod+<key> that Desktop.Services can hand to the backend on this
    # platform. A reserved one (Ctrl+Tab on :linux, which GTK refuses as an
    # accelerator) never reaches it: menu_hotkey/3 gives nil.
    entries =
      Hotkey.keys()
      |> Enum.map(&Hotkey.resolve!(Hotkey.parse!("Mod+" <> &1), platform))
      |> Enum.reject(&LiveViewNative.UI.Action.SystemShortcuts.reserved?(&1, platform))
      |> Enum.with_index()
      |> Enum.map(fn {hotkey, i} -> entry(:"key_#{i}", "Key #{i}", hotkey) end)

    # At most a handful are reserved: Tab and Insert on :linux, Insert on
    # :windows, Q, H, M, Tab, Space and F5 with Cmd on :macos.
    assert length(entries) >= length(Hotkey.keys()) - 6

    :ok = WxBackend.set_menu(ctx.handle, [%{label: "Keys", items: entries}], reply())
    wx_items = items(wx(:wxFrame, :getMenuBar, [ctx.frame]), 0)

    rejected =
      for {entry, item} <- Enum.zip(entries, wx_items),
          label(item) != entry.label <> "\t" <> WxBackend.accelerator(entry.hotkey, platform),
          do: entry.hotkey.key

    # No exceptions: every shortcut the framework draws is a real one, so the
    # page hint and the native menu never disagree.
    assert rejected == [], "wx did not accept the accelerator for #{inspect(rejected)}"
  end

  test "a later set_menu replaces the bar, and clear_menu removes it", ctx do
    :ok = WxBackend.set_menu(ctx.handle, menus(), reply())
    :ok = WxBackend.set_menu(ctx.handle, [hd(menus())], reply())
    assert wx(:wxMenuBar, :getMenuCount, [wx(:wxFrame, :getMenuBar, [ctx.frame])]) == 1

    assert WxBackend.clear_menu(ctx.handle) == :ok
    bar = wx(:wxFrame, :getMenuBar, [ctx.frame])
    assert wx(:wx, :is_null, [bar]) or wx(:wxMenuBar, :getMenuCount, [bar]) == 0
    assert WxBackend.clear_menu(ctx.handle) == :ok
  end

  test "T4: supported?(:tray) is the tray check, and without a tray set_tray is :unsupported",
       ctx do
    available = WxBackend.tray_available?()
    assert WxBackend.supported?(ctx.handle, :tray) == available

    # Where OTP binds wxTaskBarIcon::IsAvailable(), it is the answer.
    if Code.ensure_loaded?(:wxTaskBarIcon) and
         function_exported?(:wxTaskBarIcon, :isAvailable, 0) do
      assert available == (wx(:wxTaskBarIcon, :isAvailable, []) == true)
    end

    assert WxBackend.supported?(ctx.handle, :menu)
    assert WxBackend.supported?(ctx.handle, :open_file)

    unless available do
      icon = Path.join(System.tmp_dir!(), "lvn_wx_tray_#{System.unique_integer([:positive])}")
      File.write!(icon, "png")
      on_exit(fn -> File.rm(icon) end)

      {:ok, command} =
        Command.set_tray(reply: "tray", icon: icon, tooltip: "Notes", items: [:separator])

      ref = make_ref()
      assert DesktopServices.run(command, {self(), ref}) == :ok
      assert_receive {:lvn_service, ^ref, {:error, :unsupported}}
    end
  end

  test "T5: a file dialog is parented to the frame (2.1.2)", ctx do
    for params <- [
          %{kind: :open_file, title: "Open", filters: [], multiple: true},
          %{kind: :save_file, title: "Save", filters: [], suggested_name: "a.txt"}
        ] do
      dialog = WxBackend.build_file_dialog(ctx.frame, params)
      assert same?(wx(:wxWindow, :getParent, [dialog]), ctx.frame)
      wx(:wxFileDialog, :destroy, [dialog])
    end
  end

  test "restore_focus gives the WebView focus, and closing the window removes the menu", ctx do
    assert WxBackend.restore_focus(ctx.handle) == :ok
    :ok = WxBackend.set_menu(ctx.handle, menus(), reply())

    ref = Process.monitor(ctx.handle)
    assert Window.close(ctx.window) == :ok
    assert_receive {:DOWN, ^ref, :process, _, :normal}, 5_000
    assert WxBackend.clear_menu(ctx.handle) == {:error, :closed}
  end
end
