# Screens example

A small Phoenix app built with `live_view_native` that shows the screen
layer working together: log in, open a note from a list, go back. It hosts
three screens with `LiveViewNative.UI.ScreenHost`, gives every screen a URL,
slides between them, and hands the pressed note to the detail screen.

It is written once, with no platform code, so it can later move unchanged
to the shared desktop and mobile layout (R-092).

It needs only Elixir. There is no Node, esbuild or Tailwind: the browser
loads `priv/static/assets/app.js` as an ES module, which imports the Phoenix,
LiveView and `live_view_native` scripts served from their `priv/static`
folders (see `lib/screens_web/endpoint.ex`).

## Run it

```
cd examples/screens
mix deps.get
mix phx.server
```

Open http://localhost:4000. It redirects to http://localhost:4000/screens.
Set `PORT` to use another port, for example `PORT=4010 mix phx.server`.

## The screens

| Screen | URL | Module | What it shows |
|---|---|---|---|
| Log in | `/screens` | `ScreensWeb.Screens.Login` | A "Log in as demo user" button |
| Notes | `/screens/notes` | `ScreensWeb.Screens.Notes` | One button per note, and "Log out" |
| Note | `/screens/note` | `ScreensWeb.Screens.Note` | The note's title and body, and "Back" |

All of them live in `lib/screens_web/live/`, with the host
`ScreensWeb.ScreensLive` and the three static notes in `ScreensWeb.Notes`.

* **Log in** switches to the notes screen. It is a switch, not a push, so
  the login screen is not in the history and "Back" never returns to it.
* **A note button** pushes the note screen and hands it the note:

  ```elixir
  def handle_event("open", event, screen) do
    {:push, :note, screen, note: ScreensWeb.Notes.from_widget_id(event.widget_id)}
  end
  ```

  The note screen's `mount/2` sets `note: nil`; the manager merges the
  handed-over `note` after mounting and before `on_pre_enter/1`
  (docs/adr/R-019.md).
* **Back** pops back to the list. The browser's back button does the same.
* **Log out** switches back to the login screen.

The note is not part of the URL. A deep link or a reload of
`/screens/note` opens the note screen without a note: it shows "No note
selected" and an "All notes" button, because a deep link has no history to
go back to.

**Not a real login.** There are no credentials, sessions or access guards,
and `/screens/notes` opens without logging in. A real form needs
`TextField` and `Form` (R-026, R-028).

## Use it

| Control | Pointer or keyboard | Hotkey |
|---|---|---|
| Log in as demo user | click, or Tab to it and press Enter or Space | `Alt+Shift+L` |
| A note's title | click, or Tab to it and press Enter or Space | none |
| Log out | click, or Tab to it and press Enter or Space | `Alt+Shift+O` |
| Back | click, or Tab to it and press Enter or Space | `Alt+Shift+ArrowLeft` |
| All notes | click, or Tab to it and press Enter or Space | none |

On macOS, `Alt` is the Option key. Plain `Alt+ArrowLeft` stays the
browser's own back key, which also works here.

The hotkeys are shown on the buttons and exposed to screen readers with
`aria-keyshortcuts`. An app can remap or turn them off by sending the
LiveView a message, for example from a settings screen:

```elixir
send(pid, {:remap_hotkey, :back, "Alt+Shift+B"})
send(pid, {:disable_hotkey, :log_out})
```

## Test it

```
cd examples/screens
mix test
```

This suite runs through the example's own endpoint, router and layout. The
library's own suite tests the whole flow, the transitions and the
accessibility of `ScreensWeb.ScreensLive`: the root `mix.exs` compiles
`lib/screens_web/live/` into its test build, and
`test/live_view_native/examples/screens_test.exs` mounts it. Keep that
directory free of files that depend on `Screens` or `ScreensWeb` modules
outside it.

## Accessibility

* Native `<button>` elements, named by their visible labels. The note
  titles are distinct, so every list button has a distinct name.
* Only the current screen is in the page. Focus order is the reading
  order: the title, the note buttons, "Log out"; on a note, the title,
  the body, "Back". No keyboard trap.
* After every navigation focus moves to the new screen, and after "Back"
  (by click, hotkey or browser back) it returns to the note button that
  opened the note.
* A polite live region announces the new screen's title after every
  navigation: "Notes", "Note", "Notes", "Log in".
* The page title follows the screen: "Log in", "Notes", "Note".
* Every hotkey needs two modifiers, so none fires while typing.
* `<html lang="en">`, a `<main>` landmark, and a viewport that allows zoom.
* The only stylesheet is the library's `live_view_native_ui.css`. The only
  inline style is the transition duration, and the slide is turned off
  with `prefers-reduced-motion: reduce`.

## Local files

`mix deps.get` and `mix compile` create `deps/` and `_build/` in this
folder. They are ignored by git.
