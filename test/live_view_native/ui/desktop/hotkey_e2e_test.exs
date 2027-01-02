defmodule LiveViewNative.UI.Desktop.HotkeyE2ETest do
  # R-064 (docs/adr/R-064.md, D10): a real key press in a real desktop window.
  #
  # The page is LiveViewNativeTest.UI.HotkeyMenu.AppLive, whose "File" menu
  # has "Open" with Mod+O, and whose Button "open" is bound to the same
  # action. The test opens the window titled "R-064 hotkeys", waits for the
  # native menu, runs the shell command in LVN_E2E_SEND_KEYS (set by
  # ci/platform/<platform>/R-064.sh) to press Ctrl+O in the focused window,
  # and checks that the handler ran exactly once: one observer message and
  # "Calls: 1" in the page. Whichever path sees the key first (the native
  # accelerator or the LvnHotkeys hook in the WebView), the other one must
  # not run the handler a second time.
  #
  # Tagged only :platform_e2e, which test/test_helper.exs excludes by
  # default, so `mix test --only wx` does not run it. Run it with
  # `mix test --only platform_e2e` from the platform script. Without
  # LVN_E2E_SEND_KEYS it fails, so it can never pass without a key press.
  use ExUnit.Case, async: false

  alias LiveViewNative.UI.{Desktop, Window}
  alias LiveViewNativeTest.DesktopEndpoint

  @moduletag :platform_e2e
  @moduletag :capture_log
  @moduletag timeout: 120_000

  case :application.get_env(:live_view_native, :wx_skip_reason) do
    {:ok, reason} when is_binary(reason) -> @moduletag skip: reason
    _ -> :ok
  end

  @title "R-064 hotkeys"

  @base_config [
    secret_key_base: String.duplicate("desktop-secret-", 5),
    live_view: [signing_salt: "desktopLiveSalt1"],
    render_errors: [formats: [html: LiveViewNativeTest.DesktopErrorHTML], layout: false],
    http: [ip: {127, 0, 0, 1}, port: 4998],
    url: [host: "example.com", port: 443, scheme: "https", path: "/"]
  ]

  @env_keys [
    :project,
    :target,
    :window_backend,
    :window_available?,
    :desktop_services_backend,
    :hotkey_menu_on_mount,
    :hotkey_menu_observer,
    DesktopEndpoint
  ]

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

    Application.put_env(:live_view_native, :target, host_platform())
    Application.put_env(:live_view_native, DesktopEndpoint, @base_config)
    Application.put_env(:live_view_native, :hotkey_menu_on_mount, true)
    Application.put_env(:live_view_native, :hotkey_menu_observer, self())

    Application.put_env(:live_view_native, :project,
      app: :hotkey_e2e_test,
      name: "Hotkey E2E Test",
      id: "dev.phexalia.hotkeye2e",
      version: "0.1.0",
      icon: "assets/icon.svg",
      start: "/hotkeys",
      router: LiveViewNativeTest.DesktopRouter,
      permissions: []
    )

    name = :"lvn_hotkey_e2e_desktop_#{System.unique_integer([:positive])}"
    {:ok, desktop} = Desktop.start(endpoint: DesktopEndpoint, start: "/hotkeys", name: name)
    on_exit(fn -> Desktop.stop(name) end)
    start_supervised!(DesktopEndpoint)

    {:ok, window} = Window.open(url: desktop, title: @title)
    on_exit(fn -> Window.close(window) end)

    handle = :sys.get_state(window.pid).handle
    %{env: env, frame: frame, webview: webview} = Window.WxBackend.info(handle)
    :ok = apply(:wx, :set_env, [env])

    {:ok, frame: frame, webview: webview}
  end

  defp host_platform do
    case :os.type() do
      {:win32, _} -> :windows
      {:unix, :darwin} -> :macos
      _ -> :linux
    end
  end

  defp wx(module, fun, args), do: apply(module, fun, args)

  # On Windows `bash` on the PATH may be WSL's, so the command runs in cmd.
  defp run_shell(command) do
    case :os.type() do
      {:win32, _} -> System.cmd("cmd", ["/c", command], stderr_to_stdout: true)
      _ -> System.cmd("bash", ["-c", command], stderr_to_stdout: true)
    end
  end

  defp output_dir do
    dir = System.get_env("LVN_E2E_OUTPUT", "ci/output")
    File.mkdir_p!(dir)
    dir
  end

  defp wait_until(fun, timeout_ms) do
    deadline = System.monotonic_time(:millisecond) + timeout_ms

    Stream.repeatedly(fn ->
      if fun.(), do: :ok, else: Process.sleep(100) && :wait
    end)
    |> Enum.find(fn result ->
      result == :ok or System.monotonic_time(:millisecond) > deadline
    end)

    fun.()
  end

  defp menu_ready?(frame) do
    bar = wx(:wxFrame, :getMenuBar, [frame])
    not wx(:wx, :is_null, [bar]) and wx(:wxMenuBar, :getMenuCount, [bar]) == 1
  end

  # wxWebView:getPageText/1 needs the WebKitGTK web extension on Linux, which
  # distribution builds of wx often lack (it then returns ""), so the text is
  # read with JavaScript, which every backend supports.
  defp page_text(webview) do
    case wx(:wxWebView, :runScript, [webview, "document.body ? document.body.innerText : ''"]) do
      {true, text} -> to_string(text)
      _ -> to_string(wx(:wxWebView, :getPageText, [webview]))
    end
  end

  # Diagnostics only: records the keydown events the page sees, so that a
  # failure says whether the key press reached the WebView at all.
  @record_keys """
  window.__lvnE2EKeys = [];
  window.addEventListener('keydown', function (e) {
    window.__lvnE2EKeys.push((e.ctrlKey ? 'Control+' : '') + (e.metaKey ? 'Meta+' : '') + e.key);
  }, true);
  'recording'
  """

  defp page_focus(webview) do
    script = """
    JSON.stringify({
      hasFocus: document.hasFocus(),
      active: document.activeElement ? (document.activeElement.id || document.activeElement.tagName) : null,
      keys: window.__lvnE2EKeys || null,
      text: document.body ? document.body.innerText.slice(0, 40) : ''
    })
    """

    case wx(:wxWebView, :runScript, [webview, script]) do
      {true, text} -> to_string(text)
      other -> "runScript gave #{inspect(other)}"
    end
  catch
    kind, reason -> "no page state (#{inspect(kind)} #{inspect(reason)})"
  end

  # Evidence for the CI log: a PNG of the window, taken from the screen.
  # Never fails the test; the assertions above are the proof.
  defp screenshot(frame, name) do
    path = Path.join(output_dir(), name)
    {x, y} = wx(:wxWindow, :getScreenPosition, [frame])
    {w, h} = wx(:wxWindow, :getSize, [frame])
    bitmap = wx(:wxBitmap, :new, [w, h])
    memory = wx(:wxMemoryDC, :new, [bitmap])
    screen = wx(:wxScreenDC, :new, [])
    wx(:wxDC, :blit, [memory, {0, 0}, {w, h}, screen, {x, y}])
    wx(:wxMemoryDC, :destroy, [memory])
    wx(:wxScreenDC, :destroy, [screen])
    wx(:wxBitmap, :saveFile, [bitmap, path, :wxe_util.get_const(:wxBITMAP_TYPE_PNG)])
    IO.puts("R-064 e2e: screenshot #{path}")
  catch
    kind, reason -> IO.puts("R-064 e2e: no screenshot (#{inspect(kind)} #{inspect(reason)})")
  end

  test "one real Ctrl+O press in the focused window runs the Open handler exactly once (2.1.1)",
       ctx do
    command = System.get_env("LVN_E2E_SEND_KEYS")

    if command in [nil, ""] do
      flunk("LVN_E2E_SEND_KEYS is not set; run this test from ci/platform/<platform>/R-064.sh")
    end

    assert wait_until(fn -> menu_ready?(ctx.frame) end, 30_000),
           "the native menu was not set within 30 s"

    assert wait_until(fn -> page_text(ctx.webview) =~ "Calls: 0" end, 30_000),
           "the page did not render within 30 s: #{inspect(page_text(ctx.webview))}"

    # Let the LvnHotkeys hook mount after the LiveView connected.
    Process.sleep(1_000)

    # A user who presses a key has the window focused. Raise the frame and
    # give the WebView keyboard focus, as the window does after it loads,
    # so the press reaches this window whichever way the OS restores focus.
    wx(:wxWindow, :raise, [ctx.frame])
    wx(:wxWindow, :setFocus, [ctx.webview])
    _ = wx(:wxWebView, :runScript, [ctx.webview, @record_keys])
    Process.sleep(500)
    IO.puts("R-064 e2e: before the press: #{page_focus(ctx.webview)}")
    screenshot(ctx.frame, "R-064-before.png")

    {out, status} = run_shell(command)
    IO.puts("R-064 e2e: key command exited #{status}: #{out}")
    assert status == 0, "the key command failed (#{status}): #{out}"

    source =
      receive do
        {:hotkey_menu_call, source, "open"} -> source
      after
        5_000 ->
          screenshot(ctx.frame, "R-064-no-handler.png")

          flunk("""
          no handler ran within 5 s of the key press.
          Page after the press: #{page_focus(ctx.webview)}
          (keys = the keydown events the page saw; none means the key never
          reached the WebView, and no menu event means wx did not see it)
          """)
      end

    IO.puts("R-064 e2e: the handler ran through #{inspect(source)}")

    # A second delivery of the same press would arrive within this second.
    Process.sleep(1_000)
    refute_received {:hotkey_menu_call, _, _}

    assert wait_until(fn -> page_text(ctx.webview) =~ "Calls: 1" end, 5_000),
           "the page does not read Calls: 1: #{inspect(page_text(ctx.webview))}"

    IO.puts("R-064 e2e: page text after the press: #{inspect(page_text(ctx.webview))}")
    # Let WebKit composite the new text before the screen is read.
    wx(:wxWindow, :refresh, [ctx.frame])
    wx(:wxWindow, :update, [ctx.frame])
    Process.sleep(1_500)
    screenshot(ctx.frame, "R-064-after.png")
  end
end
