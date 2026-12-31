{:ok, _} = LiveViewNativeTest.Endpoint.start_link()

# For mix tests
Mix.shell(Mix.Shell.Process)

# The :wx tests open a real desktop window (docs/adr/R-039.md, D9). They need
# an OTP build with :wx and :wxWebView and, on Linux, a display. Run them on
# purpose with `mix test --only wx`, for example under `xvfb-run`.
wx_skip_reason =
  cond do
    :os.type() == {:unix, :linux} and
        Enum.all?(["DISPLAY", "WAYLAND_DISPLAY"], &(System.get_env(&1) in [nil, ""])) ->
      "no display (DISPLAY and WAYLAND_DISPLAY are unset)"

    not Code.ensure_loaded?(:wx) ->
      ":wx is not in this OTP build (on Debian and Ubuntu: apt install erlang-wx)"

    not Code.ensure_loaded?(:wxWebView) ->
      ":wxWebView is not in this OTP build"

    not LiveViewNative.UI.Window.available?() ->
      ":wxWebView has no usable backend, or wx did not start within 5 s " <>
        "(on Linux a missing D-Bus session bus can stall GTK; run under dbus-run-session)"

    true ->
      nil
  end

# `--only wx` overrides the exclusion below, so the wx test module also tags
# itself `:skip` with this reason: on a machine without wx it skips cleanly
# instead of failing on `{:error, :unsupported}`.
Application.put_env(:live_view_native, :wx_skip_reason, wx_skip_reason)

wx_exclude =
  if wx_skip_reason do
    IO.puts("Excluding :wx tests: #{wx_skip_reason}. Run them with mix test --only wx.")
    [:wx]
  else
    []
  end

# WebKitGTK aborts the VM at exit once a wx WebView has been destroyed: its
# atexit handler unrefs a GObject from an ERTS scheduler thread, not the GTK
# main thread (seen with libwebkit2gtk-4.1 on Linux). Every test passes, yet
# `mix test` exits 134 with a core dump. When the :wx tests can run, the VM
# therefore halts without running C atexit handlers, keeping the exit status.
System.at_exit(fn status ->
  if is_nil(wx_skip_reason) do
    # Lets the stdio port write ExUnit's last lines before the halt.
    Process.sleep(100)
    :erlang.halt(status, flush: false)
  end
end)

# The :release tests build and start a real release of examples/counter
# (docs/adr/R-095.md). Run them with `mix test --only release`.
# The :platform_e2e tests press real keys in a real desktop window and need
# a key-sending command from ci/platform/<platform>/R-064.sh
# (docs/adr/R-064.md, D10). Run them with `mix test --only platform_e2e`.
ExUnit.start(exclude: [:release, :platform_e2e | wx_exclude])
