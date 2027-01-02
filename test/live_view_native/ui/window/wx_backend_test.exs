defmodule LiveViewNative.UI.Window.WxBackendTest do
  # R-039 (docs/adr/R-039.md): a real :wx window on the desktop runtime's
  # loopback URL. Excluded by test/test_helper.exs when :wx, :wxWebView or a
  # display is missing; run with `mix test --only wx` (on Linux CI under
  # `xvfb-run`). Not async: it writes the application env and opens ports.
  #
  # wx is called through apply/3, so this file compiles without warnings on
  # an OTP build without :wx.
  use ExUnit.Case, async: false

  alias LiveViewNative.UI.{Desktop, Window}
  alias LiveViewNative.UI.Window.WxBackend
  alias LiveViewNativeTest.DesktopEndpoint

  @moduletag :wx
  @moduletag :capture_log

  # Set by test/test_helper.exs when :wx, :wxWebView or a display is missing.
  # `:skip` still applies under `mix test --only wx`.
  # Read with :application, as Application.get_env/2 in a module body warns.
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

  @env_keys [:project, :desktop_test_pid, :window_backend, :window_available?, DesktopEndpoint]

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

    Application.delete_env(:live_view_native, :window_backend)
    Application.delete_env(:live_view_native, :window_available?)
    Application.put_env(:live_view_native, DesktopEndpoint, @base_config)
    Application.put_env(:live_view_native, :desktop_test_pid, self())

    Application.put_env(:live_view_native, :project,
      app: :window_wx_test,
      name: "Window Wx Test",
      id: "dev.phexalia.windowwx",
      version: "0.1.0",
      icon: "assets/icon.svg",
      start: "/desk",
      router: LiveViewNativeTest.DesktopRouter,
      permissions: []
    )

    name = :"lvn_wx_desktop_#{System.unique_integer([:positive])}"
    {:ok, desktop} = Desktop.start(endpoint: DesktopEndpoint, start: "/desk", name: name)
    on_exit(fn -> Desktop.stop(name) end)
    start_supervised!(DesktopEndpoint)

    {:ok, desktop: desktop, window_name: :"lvn_wx_window_#{System.unique_integer([:positive])}"}
  end

  defp wx(module, fun, args), do: apply(module, fun, args)

  # Opens a window with the default backend and returns it with the frame
  # and the WebView, after taking the backend's wx env into this process.
  defp open!(ctx, opts \\ []) do
    {:ok, window} = Window.open([url: ctx.desktop, name: ctx.window_name] ++ opts)
    on_exit(fn -> Window.close(window) end)
    assert window.backend == WxBackend

    handle = :sys.get_state(window.pid).handle
    assert is_pid(handle)
    %{env: env, frame: frame, webview: webview} = WxBackend.info(handle)
    :ok = wx(:wx, :set_env, [env])
    {window, handle, frame, webview}
  end

  defp style(frame), do: wx(:wxWindow, :getWindowStyleFlag, [frame])
  defp has?(style, flag), do: Bitwise.band(style, Map.fetch!(WxBackend.style_flags(), flag)) != 0

  defp same?(a, b), do: elem(a, 1) == elem(b, 1)

  defp inside?(window, ancestor) do
    cond do
      wx(:wx, :is_null, [window]) -> false
      same?(window, ancestor) -> true
      true -> inside?(wx(:wxWindow, :getParent, [window]), ancestor)
    end
  end

  # Whether the page in `webview` reports document.hasFocus(): keys reach it.
  defp page_focused?(webview) do
    wx(:wxWebView, :runScript, [webview, "String(document.hasFocus())"]) == {true, ~c"true"}
  end

  defp wait_until(fun, tries \\ 50) do
    cond do
      fun.() -> true
      tries == 0 -> false
      true -> Process.sleep(100) && wait_until(fun, tries - 1)
    end
  end

  test "W1: title defaults to the manifest name (2.4.2, 4.1.2); size and min size are set", ctx do
    {_window, _handle, frame, _webview} = open!(ctx, size: {800, 600}, min_size: {400, 300})

    assert to_string(wx(:wxTopLevelWindow, :getTitle, [frame])) == "Window Wx Test"
    assert wx(:wxWindow, :getSize, [frame]) == {800, 600}
    assert wx(:wxWindow, :getMinSize, [frame]) == {400, 300}
  end

  test "W2: resizable: false drops the resize border but keeps close box and system menu (2.1.2)",
       ctx do
    {window, _handle, frame, _webview} = open!(ctx, resizable: false)
    fixed = style(frame)
    refute has?(fixed, :resize_border)
    assert has?(fixed, :close_box)
    assert has?(fixed, :system_menu)
    Window.close(window)

    {_window, _handle, frame, _webview} = open!(ctx)
    assert has?(style(frame), :resize_border)
  end

  test "W3 and W6: the page loads through the token cookie and the WebView gets focus (2.1.1, 2.4.3)",
       ctx do
    {_window, _handle, frame, webview} = open!(ctx)

    # The LiveView mounted over the socket: WebKit followed the 302, kept the
    # desktop cookie and sent it on the WebSocket upgrade.
    assert_receive {:desktop_live_mounted, true}, 20_000

    # wx's own record of the focus. Necessary but not sufficient: the page
    # itself is asked in the :page_focus test below.
    assert wait_until(fn ->
             focus = wx(:wxWindow, :findFocus, [])
             inside?(focus, webview)
           end),
           "the WebView or one of its children must have keyboard focus"

    refute to_string(wx(:wxTopLevelWindow, :getTitle, [frame])) =~ "desktop-live-ok"
  end

  # R-041: the page itself must report the focus. wx's own record
  # (findFocus/0, W6 above) is not enough: in R-041 validation it named the
  # WebView while WebKitGTK never got the toolkit focus, and the page saw no
  # key until Tab was pressed (docs/adr/R-041.md, validation note on keyboard
  # focus).
  #
  # Tagged :page_focus because the result depends on the window being the
  # system foreground window, which a CI runner may not grant: on the Windows
  # runner erl.exe is never allowed into the foreground (docs/adr/R-041.md,
  # fifth validation round). `mix test --only wx` runs it; Linux gates on it
  # (ci/platform/linux/R-041.sh and R-064.sh), and the Windows claim belongs
  # to R-043.
  @tag :page_focus
  test "R-041: the page reports document.hasFocus() without a key or pointer action (2.1.1, 2.4.3)",
       ctx do
    {_window, handle, frame, webview} = open!(ctx)
    assert_receive {:desktop_live_mounted, true}, 20_000

    # Up to 15 s: WxBackend keeps moving the focus into the page for about
    # 10 s after the load while the page has none (docs/adr/R-041.md).
    focused? = wait_until(fn -> page_focused?(webview) end, 150)

    assert focused?,
           "document.hasFocus() must be true in the WebView without any key or pointer action " <>
             "(frame active in its thread: #{inspect(wx(:wxTopLevelWindow, :isActive, [frame]))})"

    # WxBackend.page_focused?/1 asks the same page from the frame's process.
    # It gets the same 15 s as above: the test's own probe can see the focus
    # a moment before the backend's 200 ms focus step settles it, and the
    # backend then reports false once and true ~200 ms later (R-042
    # validation, seen under Xvfb). It must still end up true.
    assert wait_until(fn -> WxBackend.page_focused?(handle) == true end, 150),
           "WxBackend.page_focused?/1 must report the page focus as well"
  end

  # R-041: a newly opened window is the active top-level window once its page
  # has loaded, so a keyboard user can type at once without a pointer action
  # (2.1.1, 2.4.3). wxGTK marks a frame active on an X FocusIn event. This
  # does not tell an explicit X input focus apart from PointerRoot focus with
  # the pointer over the frame; ci/platform/linux/R-041.sh checks the X input
  # focus itself with `xdotool getwindowfocus`.
  test "R-041: the frame becomes the active top-level window once the page has loaded (2.1.1, 2.4.3)",
       ctx do
    {_window, _handle, frame, _webview} = open!(ctx)
    assert_receive {:desktop_live_mounted, true}, 20_000

    assert wait_until(fn -> wx(:wxTopLevelWindow, :isActive, [frame]) end),
           "the frame must hold the system keyboard focus without any pointer action"
  end

  test "R-041: page_focused?/1 asks the page in the window", ctx do
    {_window, handle, _frame, webview} = open!(ctx)
    assert_receive {:desktop_live_mounted, true}, 20_000

    # Whatever the page reports, page_focused?/1 gives the same answer. That
    # the answer is `true` is the :page_focus test above.
    assert wait_until(fn -> WxBackend.page_focused?(handle) == page_focused?(webview) end)
  end

  test "W4: a close_window event notifies the owner and the backend exits :normal (2.1.2)", ctx do
    {window, handle, frame, _webview} = open!(ctx)
    ref = Process.monitor(handle)

    wx(:wxWindow, :close, [frame])

    assert_receive {:lvn_window, %Window{pid: pid}, :closed}, 5_000
    assert pid == window.pid
    assert_receive {:DOWN, ^ref, :process, _, :normal}, 5_000
  end

  test "R-041: request_close/1 sends the close box's event, like W4", ctx do
    {window, handle, _frame, _webview} = open!(ctx)
    ref = Process.monitor(handle)

    assert WxBackend.request_close(handle) == :ok

    assert_receive {:lvn_window, %Window{pid: pid}, :closed}, 5_000
    assert pid == window.pid
    assert_receive {:DOWN, ^ref, :process, _, :normal}, 5_000
    assert WxBackend.request_close(handle) == {:error, :closed}
  end

  test "W5: Window.close/1 destroys the frame and is idempotent", ctx do
    {window, handle, _frame, _webview} = open!(ctx)
    ref = Process.monitor(handle)

    assert Window.close(window) == :ok
    assert_receive {:DOWN, ^ref, :process, _, :normal}, 5_000
    assert Window.close(window) == :ok
    refute_received {:lvn_window, _, :closed}
  end

  test "set_title/2 changes the frame title", ctx do
    {window, _handle, frame, _webview} = open!(ctx)

    assert Window.set_title(window, "Counter") == :ok
    assert to_string(wx(:wxTopLevelWindow, :getTitle, [frame])) == "Counter"
  end
end

defmodule LiveViewNative.UI.Window.WxBackendChoiceTest do
  # R-043 (docs/adr/R-043.md, D4): which :wxWebView backend is created. Pure,
  # so it runs on every machine, with no display and no :wx. It is a module
  # of its own because the module above has @moduletag :wx, which a single
  # test cannot remove.
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.Window.WxBackend

  # An available?/1 function that records every name it is asked about.
  defp recorder(available) do
    test = self()

    fn name ->
      send(test, {:asked, name})
      name in available
    end
  end

  defp asked do
    receive do
      {:asked, name} -> [name | asked()]
    after
      0 -> []
    end
  end

  test "R-043 :windows returns wxWebViewEdge when WebView2 is available" do
    assert WxBackend.webview_backend(:windows, fn _ -> true end) == "wxWebViewEdge"
    assert WxBackend.webview_backend(:windows, fn _ -> true end, "wxWebViewIE") == "wxWebViewEdge"
  end

  test "R-043 :windows with only wxWebViewIE returns one line naming the WebView2 Runtime" do
    assert {:error, line} = WxBackend.webview_backend(:windows, &(&1 == "wxWebViewIE"))
    assert line =~ "WebView2 Runtime"
    assert line =~ "https://developer.microsoft.com/microsoft-edge/webview2/"
    refute line =~ "\n"
  end

  test "R-043 :windows never returns or asks for wxWebViewIE" do
    for available <- [[], ["wxWebViewIE"], ["wxWebViewEdge"], ["wxWebViewIE", "wxWebViewEdge"]],
        default <- [nil, "wxWebViewIE"] do
      result = WxBackend.webview_backend(:windows, recorder(available), default)

      refute result == "wxWebViewIE"
      refute "wxWebViewIE" in asked()

      if "wxWebViewEdge" in available,
        do: assert(result == "wxWebViewEdge"),
        else: assert({:error, _} = result)
    end
  end

  test "R-043 :linux keeps the order of R-039: the wx default, then WebKit, Edge, IE" do
    assert WxBackend.webview_backend(:linux, fn _ -> true end, "wxWebViewWebKit") ==
             "wxWebViewWebKit"

    assert WxBackend.webview_backend(:linux, fn _ -> true end) == "wxWebViewWebKit"
    assert WxBackend.webview_backend(:linux, &(&1 == "wxWebViewEdge")) == "wxWebViewEdge"
    assert WxBackend.webview_backend(:linux, &(&1 == "wxWebViewIE")) == "wxWebViewIE"
    assert {:error, _} = WxBackend.webview_backend(:linux, fn _ -> false end)

    WxBackend.webview_backend(:linux, recorder([]), "custom")
    assert asked() == ["custom", "wxWebViewWebKit", "wxWebViewEdge", "wxWebViewIE"]
  end
end
