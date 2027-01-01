# Gallery example

A Phoenix app built with `live_view_native` that shows every core widget on
its own screen. Open `/gallery/<widget>` to read a short, working use of one
widget, such as `/gallery/slider`.

It is written once, with no code for any single platform, so later the
desktop (R-041, R-092) and mobile (R-045 to R-048) renderers can run the
same screens unchanged and show at once which widgets they do not support
yet.

It needs only Elixir. There is no Node, esbuild or Tailwind: the browser
loads `priv/static/assets/app.js` as an ES module, which imports the Phoenix,
LiveView and `live_view_native` scripts served from their `priv/static`
folders (see `lib/gallery_web/endpoint.ex`). The example has no CSS of its
own.

## Run it

```
cd examples/gallery
mix deps.get
mix phx.server
```

Open http://localhost:4000. It redirects to http://localhost:4000/gallery.
Set `PORT` to use another port, for example `PORT=4010 mix phx.server`.

## Run it on Linux

The same sources open in a desktop window titled "Widget gallery":

```
cd examples/gallery
mix deps.get
mix ui.run linux
```

It needs a desktop session and the packages listed in the counter
example's README (`erlang-wx` and WebKitGTK). The name, identifier, icon
and start screen come from the `ui:` manifest in `mix.exs`.

## How it is built

* `GalleryWeb.Catalog` is the single list of entries: one per module of
  `LiveViewNative.UI.Widgets.core/0`, with the screen name, the title (the
  widget type), the group and a one-line description.
* `GalleryWeb.GalleryLive` hosts the index and the 64 widget screens with
  `LiveViewNative.UI.ScreenHost` at `/gallery` and `/gallery/:screen`. There
  is no screen transition.
* `GalleryWeb.Screens.Index` shows one `Card` per group with one pressable
  `ListTile` per widget. Pressing a tile opens that widget's screen.
* Every widget screen does `use GalleryWeb.WidgetScreen`, which builds the
  `Scaffold`, the `AppBar` with the widget type as heading, and "Back". The
  screen module only writes its demo and its event handlers:

  ```elixir
  defmodule GalleryWeb.Screens.Slider do
    use GalleryWeb.WidgetScreen, name: :slider, title: "Slider"

    @impl GalleryWeb.WidgetScreen
    def init(screen), do: assign(screen, volume: 40)

    @impl GalleryWeb.WidgetScreen
    def demo(assigns) do
      [
        Widget.new("Slider", id: "volume", label: "Volume", value: assigns.volume,
          step: 10, value_text: "#{assigns.volume} %", events: [on_change: "volume"]),
        Widget.new("Text", [id: "volume-value"], ["Volume: #{assigns.volume}"])
      ]
    end

    @impl GalleryWeb.WidgetScreen
    def demo_event("volume", event, screen), do: {:noreply, assign(screen, volume: event.value)}
  end
  ```

* Widgets that only work inside a parent are shown inside it: `Span` in a
  `RichText`, `DropdownItem` in a `Dropdown`, `Tab` in a `TabBar`,
  `NavigationItem` in a `BottomNavigationBar` and a `Drawer`, `DialogAction`
  in a `Dialog`, `AdaptiveLayout` in an `Adaptive`, `Positioned` in a
  `Stack`, and `Expanded`, `Flexible` and `Spacer` in a `Row` or `Column`.
* A `Scaffold` cannot hold another one, so the `Scaffold`, `AppBar`,
  `Drawer`, `BottomNavigationBar` and `FloatingActionButton` screens use the
  slots of the screen's own `Scaffold`.
* `ListView` and `GridView` have static children, because screens do not
  support streams.

All of it lives in `lib/gallery_web/live/`.

## The screens

| Group | Screens (`/gallery/<name>`) |
|---|---|
| Layout | `column`, `row`, `container`, `padding`, `center`, `align`, `sized_box`, `spacer`, `expanded`, `flexible`, `stack`, `positioned`, `wrap` |
| Lists and grids | `scroll_view`, `list_view`, `grid_view` |
| Phone, tablet and desktop sizes | `adaptive`, `adaptive_layout`, `safe_area` |
| Text and media | `text`, `rich_text`, `span`, `image`, `icon` |
| Buttons | `button`, `elevated_button`, `text_button`, `outlined_button`, `icon_button`, `floating_action_button` |
| Inputs | `text_field`, `checkbox`, `switch`, `radio`, `slider`, `dropdown`, `dropdown_item`, `date_picker` |
| Forms | `form` |
| App structure | `scaffold`, `app_bar`, `tab_bar`, `tab`, `bottom_navigation_bar`, `drawer`, `navigation_item` |
| Overlays | `dialog`, `dialog_action`, `bottom_sheet`, `snackbar`, `tooltip` |
| Display | `card`, `list_tile`, `divider`, `chip`, `badge`, `avatar`, `linear_progress`, `circular_progress` |
| Animations | `animated_container`, `animated_opacity`, `animated_switcher` |
| Gestures | `gesture_detector` |
| Theme | `theme` |

The index is `/gallery`. The groups follow the "Components" table of the
library README. `Theme` is in no group of that table, so it has its own
last group.

Interactive widgets are live: each screen keeps the value in its assigns
and shows it as text, for example "Volume: 40" next to the `Slider`.
`Dialog` and `BottomSheet` have an "Open …" button, `Snackbar` has "Show
message", and the animation screens have a toggle. The `Form` screen uses a
plain-map changeset (`:valid?`, `:errors`, `:action`) and blocks submitting
until the email contains `@`. The `Adaptive` screen shows one column on a
compact screen and two on an expanded one.

## Use it

| Control | Pointer or keyboard | Hotkey |
|---|---|---|
| A tile of the index | click, or Tab to it and press Enter or Space | none |
| Back, on every widget screen | click, or Tab to it and press Enter or Space | `Alt+Shift+ArrowLeft` |
| "Run demo action", on the `Button` screen | click, or Tab to it and press Enter or Space | `Alt+Shift+D` |
| Every other demo control | as the widget documents it | none |

On macOS, `Alt` is the Option key. Plain `Alt+ArrowLeft` stays the
browser's own back key, which also works here.

After a tile was pressed, Back returns to the index and focus goes back to
that tile. On a screen opened by a link there is no history, so Back
switches to the index instead.

The hotkeys are shown on the buttons and exposed to screen readers with
`aria-keyshortcuts`. An app can remap or turn them off by sending the
LiveView a message, for example from a settings screen:

```elixir
send(pid, {:remap_hotkey, :back, "Alt+Shift+B"})
send(pid, {:disable_hotkey, :demo})
```

## Test it

```
cd examples/gallery
mix deps.get
mix test
```

This suite runs through the example's own endpoint, router and layout. The
library's own suite tests every screen: the root `mix.exs` compiles
`lib/gallery_web/live/` into its test build, and
`test/live_view_native/examples/gallery_test.exs` mounts all 65 screens,
taps every tile and Back, opens the overlays, uses every input and gesture,
and runs `assert_accessible/1` on every screen. Keep that directory free of
files that depend on `Gallery` or `GalleryWeb` modules outside it.

## Accessibility

* Every page is one `Scaffold`: one `main` landmark (the body), one banner
  (the `AppBar`) and one level 1 heading, the widget type. The root layout
  has no `<main>` of its own, so there is never a second one.
* The page title is the widget type, or "Widget gallery" on the index,
  also on the first response of a link.
* Every index tile is a native `<button>` named by a distinct widget type.
  Every control on every screen is a native control reached with Tab;
  `assert_accessible/1` passes on every screen, also with the `Dialog`,
  `BottomSheet`, `Snackbar` and `Drawer` open.
* Reading and focus order is bar, body, then any bottom bar or floating
  action button. After a tile is pressed focus moves to the new screen, and
  after Back it returns to the tile.
* A polite live region announces the new screen's title after every
  navigation. The `Snackbar` message is in a `role="status"` region and is
  announced without moving focus.
* Every gesture of the `GestureDetector` screen other than tap has a
  visible button that sends the same event.
* Every `Image` and `Avatar` has a text alternative or is decorative.
  `Badge`, `Chip` and progress values are also shown as text, so color is
  never the only signal.
* Every hotkey needs two modifiers, so none fires while typing.
* `<html lang="en">` and a viewport that allows zoom. The only stylesheet is
  the library's `live_view_native_ui.css`; no screen sets a style or an
  animation duration of its own, and the library turns motion off with
  `prefers-reduced-motion: reduce`.
* Not checked here: a real screen reader run (R-043, R-044) and screenshots.

## Local files

`mix deps.get` and `mix compile` create `deps/` and `_build/` in this
folder. They are ignored by git.
