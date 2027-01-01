# The :ui_task tests run `mix ui.run web` and `mix ui.package web` for real
# (docs/adr/R-092.md D8). Run them with `mix test --only ui_task`.
# The :desktop test opens the counter in a real desktop window
# (docs/adr/R-041.md). Run it with `xvfb-run -a mix test --only desktop`.
ExUnit.start(exclude: [:ui_task, :desktop])

# WebKitGTK aborts the VM at exit once a wx WebView has been destroyed: its
# atexit handler unrefs a GObject from an ERTS scheduler thread. Every test
# passes, yet `mix test` would exit 134. When a WebView window can open, the
# VM therefore halts without running C atexit handlers, keeping the exit
# status (the same guard as the root test/test_helper.exs).
if LiveViewNative.UI.Window.available?() do
  System.at_exit(fn status ->
    # Lets the stdio port write ExUnit's last lines before the halt.
    Process.sleep(100)
    :erlang.halt(status, flush: false)
  end)
end
