# Counter example

A minimal Phoenix app built with `live_view_native`: a text label and two
buttons, rendered in the browser through Phoenix LiveView. The screen is
`CounterWeb.CounterLive` in `lib/counter_web/live/counter_live.ex`.

It needs only Elixir. There is no Node, esbuild or Tailwind: the browser
loads `priv/static/assets/app.js` as an ES module, which imports the Phoenix,
LiveView and `live_view_native` scripts served from their `priv/static`
folders (see `lib/counter_web/endpoint.ex`).

## Run it

```
cd examples/counter
mix deps.get
mix phx.server
```

Open http://localhost:4000. Set `PORT` to use another port, for example
`PORT=4010 mix phx.server`.

## Run it on Linux

The same sources open in a desktop window:

```
cd examples/counter
mix deps.get
mix ui.run linux
```

One window titled "Counter" opens on the start page. The app is served on
a random loopback port behind a per-launch token, so port 4000 is not used.
The task ends when you close the window (or press `Ctrl+C` twice). Hot
reload is off in the window; run the task again after a change.

It needs a desktop session (X11 or Wayland) and these packages:

* Erlang/OTP with `wx`: on Debian and Ubuntu, `sudo apt install erlang-wx`.
* WebKitGTK: on Debian and Ubuntu, `sudo apt install libwebkit2gtk-4.1-0`.

When something is missing, `mix ui.run linux` exits with one line that
names it, for example `cannot open a desktop window: no display (DISPLAY
and WAYLAND_DISPLAY are unset)`.

The window's title is its accessible name, the page has keyboard focus as
soon as it has loaded, and the hotkeys below work the same as in the
browser. The window can be made as narrow as 320 px, and the page reflows.

## Package it for Linux

The same sources become a tarball that runs on a Linux desktop without
Erlang, Elixir or Mix:

```
cd examples/counter
mix deps.get
MIX_ENV=prod mix ui.package linux
```

The last line printed is the path of the tarball, for example
`_build/prod/ui/linux/counter-0.1.0-linux-x86_64.tar.gz`. Unpack it
anywhere and start it:

```
tar -xzf counter-0.1.0-linux-x86_64.tar.gz
counter-0.1.0/bin/counter-desktop
```

The same "Counter" window opens. For a menu entry with the icon, put
`counter-0.1.0/bin` on your `PATH` (or link `bin/counter-desktop` into
`~/.local/bin`) and copy `counter-0.1.0/share` into `~/.local/share`. The
menu entry is named "Counter", so a keyboard launcher finds it too.

The tarball contains Erlang, Elixir and every library the app uses. The
machine that runs it needs a desktop session, GTK 3, WebKitGTK
(`libwebkit2gtk-4.1-0` on Debian and Ubuntu) and the wxGTK libraries of the
building machine's `erlang-wx`. Build it on the same architecture as the
target machines. The package does not read `config/runtime.exs`, and it
needs no `SECRET_KEY_BASE`: the secrets are generated each time it starts.
Set `LVN_LOG_LEVEL=debug` to see every LiveView event in its output.

## Package it for Windows

The same sources, unchanged, become a zip that runs on Windows without
Erlang, Elixir or Mix. Build it on Windows with the Erlang/OTP Windows
build from erlang.org (it includes `wx`) and Elixir:

```
cd examples\counter
mix deps.get
set MIX_ENV=prod
mix ui.package windows
```

The last line printed is the path of the zip, for example
`_build/prod/ui/windows/counter-0.1.0-windows-x86_64.zip`. Unpack it
anywhere and start `counter-0.1.0\bin\counter-desktop.cmd`: double-click
it in Explorer, select it and press Enter, or run it from a console. The
same "Counter" window opens, shown by WebView2 (Microsoft Edge). A console
window stays open while the app runs; close the "Counter" window (or press
Alt+F4 in it) to quit. `mix ui.run windows` opens the same window straight
from the sources.

The zip contains Erlang, Elixir and every library the app uses. The
machine that runs it needs Windows 10 or 11, the Microsoft Edge WebView2
Runtime (part of Windows 11 and current Windows 10) and the Visual C++
2015-2022 runtime. WebView2 keeps its data in
`%LOCALAPPDATA%\dev.phexalia.counter\WebView2`, not in the unpacked folder;
set `WEBVIEW2_USER_DATA_FOLDER` to use another folder. As on Linux, no
`SECRET_KEY_BASE` is needed, and `set LVN_LOG_LEVEL=debug` before the start
shows every LiveView event. The zip is not signed, so Windows may ask you
to unblock a downloaded copy.

## Use it

| Control | Pointer or keyboard | Hotkey |
|---|---|---|
| `−` (minus) | click, or Tab to it and press Enter or Space | `Alt+ArrowDown` |
| `+` (plus) | click, or Tab to it and press Enter or Space | `Alt+ArrowUp` |

The label above the buttons reads `Count: N`. On macOS, `Alt` is the Option
key.

The hotkeys are shown on the buttons and exposed to screen readers with
`aria-keyshortcuts`. An app can remap or turn them off by sending the
LiveView a message, for example from a settings screen:

```elixir
send(pid, {:remap_hotkey, :increment, "Alt+Shift+ArrowUp"})
send(pid, {:disable_hotkey, :decrement})
```

## Test it

```
cd examples/counter
mix test
```

The desktop smoke test opens the counter in a real window and is excluded
by default. On Linux with the packages above, run it with:

```
xvfb-run -a mix test --only desktop
```

`mix test --only ui_task` runs `mix ui.run web`, `mix ui.package web` and,
on Linux, `mix ui.package linux` for real. It takes a few minutes. On
Windows, `mix test --only ui_task:windows` runs `mix ui.package windows`
for real.

The library's own suite also tests `CounterWeb.CounterLive`: the root
`mix.exs` compiles `lib/counter_web/live/` into its test build, and
`test/live_view_native/examples/counter_test.exs` mounts it. Keep that
directory free of files that depend on other `Counter` or `CounterWeb`
modules.

## Accessibility

* Native `<button>` elements, named by their visible labels. The minus label
  is U+2212 MINUS SIGN, not a hyphen, so screen readers speak it.
* Focus order: the count, then `−`, then `+`. No `tabindex`, no keyboard trap.
* Both hotkeys need a modifier, so they never fire while typing.
* `<html lang="en">`, a page title, a `<main>` landmark, and a viewport that
  allows zoom.
* The only stylesheet is the library's `live_view_native_ui.css`.

**Known gap:** the new count is not yet announced to screen readers (R-063).
After pressing a button or a hotkey, move to the label to hear the new value.

## Local files

`mix deps.get` and `mix compile` create `deps/` and `_build/` in this
folder. They are ignored by git.
