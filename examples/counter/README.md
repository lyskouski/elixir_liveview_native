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
