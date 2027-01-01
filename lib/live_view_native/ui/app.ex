defmodule LiveViewNative.UI.App do
  @moduledoc """
  Renders a `LiveViewNative.UI.Widget` tree as HTML inside a Phoenix
  LiveView.

  This module connects the ADR 0001 pipeline to Phoenix LiveView. A LiveView
  that uses it implements `c:widget_tree/1` instead of
  `c:Phoenix.LiveView.render/1`. The tree is rendered with
  `LiveViewNative.UI.HTMLRenderer`, LiveView sends the HTML to the browser,
  and LiveView's DOM patching updates the page, matching elements by `id`.
  See `docs/adr/R-008.md`.

  ## Usage

  Add `use LiveViewNative.UI.App` after `use Phoenix.LiveView`:

      defmodule MyAppWeb.CounterLive do
        use MyAppWeb, :live_view
        use LiveViewNative.UI.App, title: "Counter"

        alias LiveViewNative.UI.Widget

        def mount(_params, _session, socket), do: {:ok, assign(socket, count: 0)}

        @impl LiveViewNative.UI.App
        def widget_tree(assigns) do
          Widget.new("Column", [], [
            Widget.new("Text", [id: "count"], [to_string(assigns.count)])
          ])
        end
      end

  `c:widget_tree/1` returns either a `%LiveViewNative.UI.Widget{}` or a
  `~LVN` template:

      import LiveViewNative.Component, only: [sigil_LVN: 2]

      def widget_tree(assigns) do
        ~LVN\"""
        <Column><Text id="count">{@count}</Text></Column>
        \"""
      end

  ## Options

  Options are checked at compile time. Anything wrong raises
  `ArgumentError` with a message that names the problem.

    * `:widgets` - a literal list of modules that
      `use LiveViewNative.UI.WidgetDef`. It is the only source of widget
      types a `~LVN` template may use and the definitions a `%Widget{}` tree
      is checked against. The default is `LiveViewNative.UI.Widgets.core/0`.
      Each module must declare a type from `LiveViewNative.UI.Widgets.core/0`,
      because `LiveViewNative.UI.HTMLRenderer` renders only those, and no two
      modules may declare the same type. The exception is a composite
      widget (`use LiveViewNative.UI.WidgetDef, type: ..., composite: true`,
      `docs/adr/R-036.md`): it declares its own type, which must not be a
      core type, and is expanded into the widgets it builds before
      rendering (`LiveViewNative.UI.Composite`). The widgets a composite
      builds must also be in `:widgets`; otherwise rendering reports
      `:unknown_widget_type` at the composite.
    * `:title` - optional non-blank text. When set, an `on_mount` hook
      assigns it to `:page_title` unless `:page_title` is already assigned.
      A `mount/3` that assigns its own `:page_title` overrides it.

  `use LiveViewNative.UI.App` before `use Phoenix.LiveView` also raises
  `ArgumentError`.

  ## How rendering works

  `use LiveViewNative.UI.App` defines `render/1` for you. On every LiveView
  render it:

    1. calls `c:widget_tree/1` with the assigns;
    2. converts a `%Phoenix.LiveView.Rendered{}` with
       `LiveViewNative.UI.Template.to_widget/2`, or checks a `%Widget{}` with
       `LiveViewNative.UI.WidgetDef.validate_tree/2`, using `:widgets`, and
       expands every composite with `LiveViewNative.UI.Composite.expand/2`,
       so the steps below and event decoding see only core widgets;
    3. renders the tree with `LiveViewNative.UI.HTMLRenderer.render/2`,
       passing the `c:keymap/1` result as `keymap:`, the
       `:lvn_environment` assign as `environment:` (see "Screen sizes")
       and the `:lvn_theme` assign as `theme:` (see "Themes");
    4. raises `LiveViewNative.UI.App.RenderError` if step 2 or 3 failed;
    5. returns `<div class="lvn-app">…</div>` (with `id="lvn-app"
       phx-hook="LvnHotkeys"` when there is a keymap, then the
       `LiveViewNative.UI.HTMLRenderer.theme_attrs/1` of the theme, none for
       the default theme), whose content is
       exactly `LiveViewNative.UI.HTMLRenderer.html/1` of the tree, except
       that each `ListView` with `stream` set holds its stream items (see
       "Streams"), followed by the hidden, empty
       `<div id="lvn-environment" phx-hook="LvnEnvironment" hidden></div>`.

  ## Screen sizes

  One screen serves phone, tablet and desktop sizes through the
  `"Adaptive"` and `"SafeArea"` widgets, never by asking which platform it
  runs on. See `LiveViewNative.UI.Widgets.Adaptive` and
  `docs/adr/R-093.md`.

    * `on_mount` assigns `:lvn_environment` to
      `LiveViewNative.UI.Environment.default/0` (360 px, `:compact`,
      `:touch`), so the first, disconnected render shows the compact
      layout, which works at any size.
    * The `LvnEnvironment` hook on `#lvn-environment` pushes
      `"lvn:environment"` with `%{"width" => n, "input" => "touch" |
      "pointer"}` when it mounts, on reconnect and when the width class or
      the input changes. The event is handled before any app handler: the
      payload is checked with `LiveViewNative.UI.Environment.new/1` and
      stored in `:lvn_environment`. When the width class and the input
      are unchanged nothing is assigned, so nothing re-renders. An invalid
      payload is ignored and logged without its values. `"lvn:environment"`
      is a reserved event name: your `handle_event/3` never receives it.
    * Screens and `c:widget_tree/1` may read `:lvn_environment`, but must
      not set it; the next report replaces it.
    * Events and `LiveViewNative.UI.Test` use the resolved tree, with only
      the chosen layout of each `Adaptive`, so a click or a hotkey always
      reaches the widget on screen.
    * The `#lvn-environment` id is fixed, so one UI App per page.
    * On the Web, `SafeArea` reads the insets from CSS
      `env(safe-area-inset-*)`, which browsers report only with
      `viewport-fit=cover` in the viewport meta of your root layout.

  ## Themes

  The app theme is the socket assign `:lvn_theme`, a
  `LiveViewNative.UI.Theme` built with `LiveViewNative.UI.Theme.new/1`
  (see `docs/adr/R-029.md`). When it is absent or `nil`,
  `LiveViewNative.UI.Theme.default/0` is used, whose brightness `:system`
  follows the device's light or dark setting. Any other value, or a struct
  that `LiveViewNative.UI.Theme.validate/1` rejects, raises
  `ArgumentError`.

  Assigning a new theme, for example from the `on_change` handler of a
  settings `Switch`, re-renders the page in the new colors. Only the
  attributes of the `.lvn-app` wrapper change, so focus stays where it
  was:

      def handle_event("dark_mode", %LiveViewNative.UI.Event{value: on?}, socket) do
        {:ok, theme} = LiveViewNative.UI.Theme.new(brightness: if(on?, do: :dark, else: :light))
        {:noreply, assign(socket, :lvn_theme, theme)}
      end

  The `"Theme"` widget overrides tokens for a subtree; the `Theme` widgets
  inside a stream item are checked against the theme in effect at the
  `ListView`.

  The whole tree is rendered on every update. The widget HTML is one dynamic
  value, so LiveView sends all of it on each change, and the browser patches
  only the elements that changed. A `ListView` with `stream` set is the one
  exception, see "Streams".

  ## Streams

  A `ListView` can take its items from a Phoenix LiveView stream instead of
  its children, like Flutter's `ListView.builder`. LiveView then sends only
  inserted, updated and deleted items, and the server keeps no list of
  them. See `docs/adr/R-022.md`.

      def mount(_params, _session, socket) do
        {:ok, stream(socket, :notes, Notes.list())}
      end

      @impl LiveViewNative.UI.App
      def widget_tree(_assigns) do
        Widget.new("ListView", id: "notes", label: "Notes", stream: "notes",
          events: [on_select: "open"])
      end

      @impl LiveViewNative.UI.App
      def list_item("notes", note, _assigns), do: Widget.new("Text", [], [note.title])

      def handle_event("open", %LiveViewNative.UI.Event{value: dom_id}, socket) do
        # dom_id is "notes-<id>"; it comes from the client, so look it up.
        ...
      end

  `stream_insert/4` (with `at:`), `stream_delete/3` and `stream(...,
  reset: true)` work as usual. The rules:

    * The `ListView` is rendered as a real `phx-update="stream"` container
      with the list's `id`. Each item is a `<li>` whose `id` is the stream's
      DOM id. Everything else is still `HTMLRenderer` output, and an app
      with no stream-mode `ListView` renders exactly as before.
    * Each item is built by the optional `c:list_item/3` callback, whose
      result's `id` is replaced by the stream's DOM id. The result is
      checked against `:widgets` and rendered with
      `LiveViewNative.UI.HTMLRenderer.render_list_item/3`.
    * Widgets inside a stream item can't have events, because events are
      decoded against the tree of `c:widget_tree/1`, which does not hold
      stream items. Bind `on_select` on the `ListView`: its value is the
      selected item's DOM id. Treat it as untrusted input.
    * `LiveViewNative.UI.App.RenderError` is raised, with a message that
      names the list's `id`, when the stream is not in `assigns.streams`
      (`:unknown_stream`), when the module defines no `c:list_item/3`
      (`:missing_list_item`), when `c:list_item/3` returns something that
      is not a valid widget (`:invalid_list_item`, followed by the item's
      errors), and when the module is a `LiveViewNative.UI.ScreenHost`
      (`:stream_in_screen`): screens don't support streams yet, so give
      their `ListView`s static children.

  ## Events

  Bind a widget event to a handler name in the tree, either in a `%Widget{}`
  or in `~LVN`:

      Widget.new("Button", id: "inc", label: "+", events: [on_press: "inc"])

      <Button id="inc" label="+" on_press="inc" />

  A widget with events must have an `id`. When the user activates the
  widget, your `handle_event/3` is called with the handler name and a
  `%LiveViewNative.UI.Event{}`, never with raw Web params:

      def handle_event("inc", %LiveViewNative.UI.Event{event: :on_press}, socket) do
        {:noreply, update(socket, :count, &(&1 + 1))}
      end

  Both `{:noreply, socket}` and `{:reply, map, socket}` work. See
  `LiveViewNative.UI.Event` for the struct and the wire format, and
  `docs/adr/R-009.md`.

  `use LiveViewNative.UI.App` always registers an `on_mount` hook that
  attaches a `:handle_event` hook (id `:lvn_ui_events`). For every event
  whose params contain `"lvn_widget"` it:

    1. rebuilds the current tree with `c:widget_tree/1` and the socket's
       assigns, and validates it as `render/1` does (an invalid tree raises
       `LiveViewNative.UI.App.RenderError`);
    2. decodes the params with `LiveViewNative.UI.Event.decode/3`;
    3. checks that the handler name the client sent is the one the tree
       binds for that widget and event;
    4. calls `handle_event(handler, %Event{}, socket)` and halts, so
       LiveView does not call `handle_event/3` a second time.

  A message is rejected when the widget is unknown (`:unknown_widget`), the
  event is not declared and bound, or the handler name does not match
  (`:unbound_event`), the widget is disabled (`:disabled`), the value
  does not convert (`:invalid_value`), or it is a hotkey message whose
  hotkey is not the widget's current one (`:stale_hotkey`, see "Hotkeys").
  A rejected message logs one `Logger.warning/1`, never calls
  `handle_event/3` and never crashes the LiveView. The warning never
  contains the event's value or the pressed hotkey.

  **Forms** (`docs/adr/R-028.md`). A submit of a
  `LiveViewNative.UI.Widgets.Form` whose changeset is invalid never calls
  `handle_event/3`, whether it came from the submit button, Enter in a
  field, the hotkey or a forged message. It logs nothing, because a
  blocked submit is normal use. The form's id is added to the
  `:lvn_submitted_forms` assign (a `MapSet`), and from then on the form is
  rendered with a copy of its changeset whose `:action` is `:submit` when
  the app's `:action` is `nil`, so its errors are shown. A submit that is
  delivered removes the id again.

  The event name `"lvn:environment"` is reserved too (see "Screen sizes").

  The params `"lvn_widget"`, `"lvn_event"` and `"lvn_hotkey"` are reserved. Every event
  without `"lvn_widget"`, such as one from your own `phx-click` element or
  `render_hook/3`, reaches `handle_event/3` with its raw params as usual.

  ## Hotkeys

  A button widget (`Button`, `ElevatedButton`, `TextButton`,
  `OutlinedButton`, `IconButton` or `FloatingActionButton`) can name an
  action from a `LiveViewNative.UI.Action.Keymap` with its `action` prop.
  Its effective hotkey then triggers the button's `on_press`,
  through the same `handle_event/3` clause as a click. See
  `docs/adr/R-061.md` and `docs/adr/R-025.md`.

  Return the keymap from the optional `c:keymap/1` callback and keep it in
  assigns:

      alias LiveViewNative.UI.Action
      alias LiveViewNative.UI.Action.Keymap

      def mount(_params, _session, socket) do
        {:ok, keymap} =
          Keymap.new([Action.new!(id: :save, label: "Save", hotkeys: %{default: "Ctrl+S"})])

        {:ok, assign(socket, keymap: keymap)}
      end

      @impl LiveViewNative.UI.App
      def keymap(assigns), do: assigns.keymap

      @impl LiveViewNative.UI.App
      def widget_tree(_assigns) do
        Widget.new("Button", id: "save", label: "Save", action: "save", events: [on_press: "save"])
      end

      def handle_info({:remap, hotkey}, socket) do
        {:ok, keymap} = Keymap.remap(socket.assigns.keymap, :save, :web, hotkey)
        {:noreply, assign(socket, keymap: keymap)}
      end

  The button then renders `aria-keyshortcuts="Control+S"` and a visible
  `Ctrl+S` hint. A remap or `Keymap.disable/3` changes or removes both on
  the next render. The rules:

    * **The build target picks the platform.** HTML uses the effective
      hotkey of `LiveViewNative.UI.Action.current_platform/0`, which is the
      build target (`LiveViewNative.UI.Target`). Declare `Mod` once
      (`hotkeys: %{default: "Mod+S"}`) and a macOS desktop app shows `⌘S`
      and exposes `aria-keyshortcuts="Meta+S"`, while Linux and Windows
      show `Ctrl+S`. On `:web` there is no OS detection, so a Mac browser
      shows and uses `Ctrl+S`, not `⌘S`, exactly as before. A hotkey that
      the OS or a screen reader owns on the target
      (`LiveViewNative.UI.Action.SystemShortcuts`) is never shown or
      accepted there. Screens and widgets never read the platform
      (`docs/adr/R-064.md`).
    * **Native menus show the same hotkey.** Pass the keymap to
      `LiveViewNative.UI.Command.set_menu/1` (`keymap:`), and each menu item
      gets the same effective hotkey as a native shortcut. After a remap,
      send `set_menu` again with the new keymap.
    * **Exactly once per key press.** On desktop one key press can arrive
      both as a native menu accelerator and through `LvnHotkeys`. The
      second event for the same action from the other path within
      `config :live_view_native, :hotkey_dedupe_ms` (default 300) is
      dropped, with one `Logger.debug` line naming `:duplicate_hotkey` but
      not the hotkey or the label. Clicks are never dropped.
    * **Disabled actions.** A button widget whose action has `enabled: false`
      is rendered and decoded as `disabled: true`.
    * **One hotkey app per page.** When `c:keymap/1` returns a keymap, the
      wrapper is `<div class="lvn-app" id="lvn-app" phx-hook="LvnHotkeys">`.
      The hook listens on `window` and the `id` is fixed, so two UI Apps
      with a keymap on one page are not supported. Without a keymap the
      wrapper is `<div class="lvn-app">` as before.
    * **Server check.** A hotkey message carries `"lvn_hotkey"`. It runs the
      handler only when that value equals
      `LiveViewNative.UI.Action.Hotkey.to_aria/1` of the widget's current
      hotkey on that platform; otherwise it is rejected with
      `:stale_hotkey`. The
      other checks are those of `LiveViewNative.UI.Event.decode/3`, so a
      hotkey for a disabled button is rejected with `:disabled`. A hotkey
      message for a disabled action is rejected with `:stale_hotkey`.
    * **Rendering errors.** An `action` the keymap does not have
      (`:unknown_action`), an `action` without a bound `on_press`
      (`:action_without_on_press`) and two widgets with the same `action`
      (`:duplicate_action`) raise `LiveViewNative.UI.App.RenderError`.

  The key press is handled in the browser by the `LvnHotkeys` hook in
  `priv/static/live_view_native_ui.js` of the `:live_view_native`
  application, an ES module with no dependencies. Register it in your
  `LiveSocket`. With esbuild, the Phoenix default:

      import {Hooks as LvnUiHooks} from "../../deps/live_view_native/priv/static/live_view_native_ui.js"

      let liveSocket = new LiveSocket("/live", Socket, {hooks: {...LvnUiHooks}})

  The spread registers all hooks of the file: `LvnHotkeys`, `LvnScreen`,
  which moves focus when a `LiveViewNative.UI.ScreenHost` switches
  screens, and `LvnEnvironment`, which reports the screen size (see
  "Screen sizes"). Apps that list hooks one by one must add all three.

  Without a bundler, serve the file (see "Serving the stylesheet") and
  `import` it from an `app.js` loaded with `type="module"`. If the hook is
  not registered, the hint and `aria-keyshortcuts` still show, but keys do
  nothing; clicks still work.

  The hook ignores IME composition, auto-repeat and keys another handler
  already claimed with `preventDefault`. It ignores a single-character
  hotkey (`K`, `Shift+K`, `/`) while focus is in a text field, `select`,
  `contenteditable` element or an element with role `textbox`,
  `searchbox`, `combobox` or `spinbutton`. It also leaves an editing or
  navigation key with no modifier or only Shift (`Backspace`, `Delete`,
  `Home`, `End`, the arrow keys, `Shift+Space` and the like) to a focused
  text field or `input` of any type, such as a radio button or a slider,
  so those controls keep working with the keyboard. It never calls `preventDefault`
  for a key that does not match, so Tab, Enter and Space keep working. It
  reads `aria-keyshortcuts` from the page on every key press, so a remap
  applies as soon as LiveView patches the page.

  ## Services

  An App asks for a native menu bar, a tray icon, a file dialog or a
  notification by queuing a `LiveViewNative.UI.Command` with `command/2`
  (screens of a `LiveViewNative.UI.ScreenHost` use
  `LiveViewNative.UI.Screen.command/2`). On a connected view, `on_mount`
  attaches a `:handle_info` hook (id `:lvn_services`) that runs the queue
  in order once the current callback has returned, through
  `LiveViewNative.UI.Services`, and turns each result into a call of
  `handle_event/3` with the command's `reply` name and a
  `%LiveViewNative.UI.Event{event: :on_result | :on_select}`. Every other
  message still reaches your `handle_info/2`. See `docs/adr/R-040.md`.

  Commands are built only by server code: no client message can create
  one, so a web page cannot open a dialog or post a notification. On the
  Web and on mobile every command answers `{:error, :unsupported}`.

  ## Hot reload

  While `mix ui.run` runs `LiveViewNative.UI.HotReload` (only in
  `MIX_ENV=dev`, never in a release), every connected view registers
  itself when it mounts. After a successful compile the view gets the new
  status and re-renders in its own process with the new code; its assigns
  and screen manager are unchanged. See `docs/adr/R-095.md`. Apps write no
  code for it. When hot reload is not running nothing below happens and
  the HTML is exactly as described above.

    * **Compile error panel.** While a compile error is kept, a
      `<section id="lvn-hot-reload" role="alert">` is rendered as the first
      child of `.lvn-app` (`LiveViewNative.UI.HTMLRenderer.hot_reload_overlay/2`).
      Its "Hide" button sends the reserved event `"lvn:hot_reload_hide"`,
      which hides the panel until the next error.
    * **Hide hotkey.** "Hide" is the action
      `LiveViewNative.UI.HotReload.hide_action/0`, with the default hotkey
      `Escape`. While the panel is shown it is added to the app's keymap (an
      app without a keymap gets one with only this action, so the wrapper
      gets the `LvnHotkeys` hook). An app that wants another hotkey, or
      none, adds the action to its own keymap and remaps or disables it
      there. If the app already uses `Escape`, the action has no hotkey.
    * **Notices.** "Compile error fixed" after a fix and "Restarted:
      <reason>" after a restart are written to the `#lvn-announcer` live
      region. A plain app (without screens) gets that region too, as the
      last child of `.lvn-app`.
    * **Restart.** A view is sent to the manifest's `start` path with
      `push_navigate/2`, so it mounts from scratch.
    * Reserved names while hot reload runs: the assigns `:lvn_hot_reload`,
      `:lvn_hot_reload_hidden` and `:lvn_hot_reload_notice`, the event
      `"lvn:hot_reload_hide"` (reserved always) and the flash key
      `:lvn_hot_reload`.

  ## Errors

    * An invalid tree raises `LiveViewNative.UI.App.RenderError` from
      `render/1`. Its `errors` are the ones returned by `Template`,
      `WidgetDef` or `HTMLRenderer`, unchanged. The LiveView process crashes
      and LiveView recovers in its usual way.
    * A `c:widget_tree/1` result that is neither a `%Widget{}` nor a
      `%Phoenix.LiveView.Rendered{}` raises `ArgumentError`, and so does a
      `c:keymap/1` result that is neither `nil` nor a keymap.
    * A module that defines `render/1` itself, or has a colocated
      `.html.heex` template, fails to compile with `CompileError`.

  ## Serving the stylesheet

  The HTML is styled by `priv/static/live_view_native_ui.css` of the
  `:live_view_native` application
  (`LiveViewNative.UI.HTMLRenderer.stylesheet_path/0`). Serve it from your
  endpoint:

      plug Plug.Static,
        at: "/live_view_native_ui",
        from: {:live_view_native, "priv/static"},
        only: ~w(live_view_native_ui.css live_view_native_ui.js)

  `live_view_native_ui.js` holds the hotkey and screen focus hooks (see
  "Hotkeys"); list it only
  if you load it from this path instead of bundling it. `only:` matches
  whole file names, so each file must be listed. Link the stylesheet in
  your root layout with `stylesheet/1`:

      <!DOCTYPE html>
      <html lang="en">
        <head>
          <LiveViewNative.UI.App.stylesheet />
          <.live_title>{assigns[:page_title]}</.live_title>
        </head>
        <body>
          <main>{@inner_content}</main>
        </body>
      </html>

  `lang` and `<main>` are recommended practice. They belong to your root
  layout, not to this module.

  ## Accessibility

  This module adds no widget. It makes sure that the HTML of
  `LiveViewNative.UI.HTMLRenderer`, and so its WCAG 2.1 AA semantics, reach
  the browser unchanged. Covered:

    * **Role, name and state (1.3.1, 4.1.2).** The `lvn-app` wrapper is a
      plain `<div>` with only `class="lvn-app"` (plus `id` and `phx-hook`
      when the app has a keymap): no `role`, no `aria-*` and no
      `tabindex`. Widgets keep their native elements, so a `Button` is a
      `<button>` named by its label, with the native `disabled` attribute.
      A `Text` value is read from the DOM text.
    * **Keyboard and focus order (2.1.1, 2.1.2, 2.4.3).** Every enabled
      button is a native `<button>`, reachable with Tab and activated with
      Enter or Space without script. No `tabindex` and no key handler
      attribute is added, so the keyboard cannot be trapped. Tab order is
      the tree's pre-order. The hotkey hook never calls `preventDefault`
      for a key it does not handle and does not move focus, and its
      `destroyed()` removes its listener.
    * **Hotkeys (2.1.4).** With `c:keymap/1`, a `Button` bound to an action
      shows its hotkey for the build target and exposes it as
      `aria-keyshortcuts`; native menus get the same hotkey, and keys of
      the OS and of screen readers are never used. A
      hotkey press sends the same message as a click, so it runs the same
      handler. Hotkeys can be remapped and turned off with the `Keymap`
      functions, and the change applies on the next render; a message for
      an old hotkey is rejected with `:stale_hotkey`. Single-character
      hotkeys are ignored while the user types in a field.
    * **Focus across updates (2.4.3).** Keyed widgets keep their `id` across
      renders, so LiveView's DOM patching updates the same element and focus
      stays on it. This holds after a widget event too: the pressed
      `<button id="inc">` is patched, not replaced.
    * **Disabled controls do nothing (4.1.2).** A disabled button emits no
      `phx-click`, and a message for it is still rejected on the server, so
      what a screen reader announces matches what the app does.
    * **Page titled (2.4.2).** `:title` gives every page a `:page_title`,
      which the root layout shows in `<title>`.
    * **Screen sizes (1.3.1, 1.3.4, 1.4.4, 1.4.10, 2.1.4, 2.4.3, 4.1.2).**
      The `#lvn-environment` element is empty and `hidden`, so it is not in
      the accessibility tree, and it is outside `.lvn-app`. Layouts that
      are not chosen are not in the page. After a layout switch the
      `LvnEnvironment` hook puts focus back on the element with the same
      `id`, or on the first focusable element of the same `Adaptive`, so
      focus is not left on `<body>`. Hotkeys are decoded against the
      resolved tree, so they press the button on screen. Width class and
      input are used, never orientation, and browser zoom narrows the
      width, so zooming moves to a narrower layout.
    * **Stream lists (1.3.1, 2.1.1, 2.4.3, 4.1.2).** A stream-mode
      `ListView` keeps the `HTMLRenderer` semantics: a
      `<ul role="list" aria-label="<label>">` with one `<li>` per item, and
      with `on_select` one native `<button>` per item, named by the item's
      text. DOM order, and so tab order, is stream order, including after
      `stream_insert(..., at: 0)`. Items can't hold their own controls, so
      no hotkey can point at a control that the server tree doesn't hold.
    * **Focus visible, contrast, resize and reflow (2.4.7, 1.4.3, 1.4.11,
      1.4.4, 1.4.10).** `stylesheet/1` links the `HTMLRenderer` stylesheet
      unchanged. The wrapper has no `style` attribute and this module adds no
      CSS.
    * **App structure widgets (4.1.2, 2.1.4, `docs/adr/R-030.md`).** An
      `:on_select` of a `TabBar`, `BottomNavigationBar` or `Drawer` whose
      value is not the `:value` of an enabled item is rejected
      (`:invalid_value` or `:disabled`, logged like any rejected event)
      before the handler runs. An item's `:action` hotkey sends its bar's
      `:on_select` with the item's `:value`, and the claimed hotkey is
      checked against that item's action.
    * **Overlays (4.1.2, 2.1.2, 2.1.4, `docs/adr/R-031.md`).** An event for
      a closed `Dialog`, `BottomSheet`, `Snackbar` or server-mode
      `Tooltip`, or for anything inside one, is rejected as `:closed`. While
      a `Dialog` or `BottomSheet` is open, an event for a widget outside it
      is rejected as `:inert`. A dialog's `:on_result` must carry the
      `:value` of an enabled `DialogAction` (`:invalid_value` or
      `:disabled`), and an `:on_dismiss` of a dialog with `dismissible:
      false` is `:unbound_event`. A `DialogAction`'s `:action` hotkey sends
      its dialog's `:on_result` with the action's `:value`.
    * **Hidden content (4.1.2, 2.1.4, `docs/adr/R-033.md`).** An event for a
      widget that is hidden from assistive technology, by its own
      definition or by an ancestor's (for example inside an
      `AnimatedOpacity` with `opacity: 0` or `decorative: true`, see
      `LiveViewNative.UI.WidgetDef.hidden_in_tree?/3`), is rejected as
      `:inert`, right after the overlay checks.

    * **Hot reload (1.4.1, 1.4.3, 1.4.4, 1.4.10, 1.4.11, 2.1.1, 2.1.2,
      2.1.4, 2.4.3, 2.4.7, 4.1.2, 4.1.3, `docs/adr/R-095.md`).** Only while
      `mix ui.run` runs hot reload in dev. The compile error panel is a
      non-modal `role="alert"` section named by its "Compile error"
      heading, announced once when it appears, without moving focus. It
      sets no `aria-modal`, `inert` or `aria-hidden`, so Tab still reaches
      every control of the screen. Its "Hide" button is a native
      `<button>` named "Hide compile error", first in tab order inside the
      panel, with the default hotkey `Escape` shown as a hint and exposed
      as `aria-keyshortcuts`; the hotkey can be remapped or turned off in
      the app keymap. The compiler message is a `<pre>` in a named region
      with `tabindex="0"`, so it scrolls with the keyboard, and it wraps,
      so the page never scrolls in two directions. Its colors come from
      the theme tokens, with at least 4.5:1 for text and 3:1 for the
      border and focus ring in the light and dark themes.
      "Compile error fixed" and "Restarted: <reason>" are announced by the
      polite `#lvn-announcer` region. A reload keeps `data-lvn-nav` and
      every widget `id`, so focus and scroll stay where they were. The
      terminal keys `r`, `R`, `h` and `q` are never hotkeys of the page.

  Not applicable here, or left to later items:

    * Hotkeys for a Mac browser (`⌘` instead of `Ctrl`, `:web` has no OS
      detection) and non-US keyboard layouts for digit and punctuation
      hotkeys: no roadmap item covers these yet. Mobile hotkeys: R-065.
      Checking with real screen readers that menu shortcuts are announced:
      R-066. Announcing a triggered action: no roadmap item covers this
      yet.
    * **Status messages (4.1.3).** A plain App renders no live region of
      its own, except while hot reload runs (see "Hot reload").
      `LiveViewNative.UI.ScreenHost` adds one that announces
      screen switches. Stream inserts and deletes are not announced; apps
      announce them with a `LiveViewNative.UI.Widgets.Snackbar`
      (`docs/adr/R-031.md`).
    * Streams in the screens of `LiveViewNative.UI.ScreenHost`, and focus
      when the focused stream item is deleted or the stream is reset: no
      roadmap item covers these yet.
    * Keeping focus when the focused element moves, is disabled or is
      removed inside one screen: no roadmap item covers this yet. Focus on
      a screen switch is handled by `LiveViewNative.UI.ScreenHost`.
      `assert_accessible/1`
      (`LiveViewNative.UI.Test`) checks role, name, reach and hotkeys in
      tests.
      Page landmarks (`banner`, `main`, named `navigation`) come from
      `LiveViewNative.UI.Widgets.Scaffold` and its bars (R-030). The page
      `lang` stays the app's root layout (`<html lang>`).
    * Real screen reader speech in browsers and desktop WebViews is not
      verified by `mix test` (R-066). On Windows, the CI run of R-043
      (`ci/platform/windows/R-043.sh`) checks that WebView2 exposes the
      counter's roles, names, values and `aria-keyshortcuts` through UI
      Automation; it proves the mapping, not spoken output. macOS is R-044.
  """

  use Phoenix.Component

  require Logger

  alias LiveViewNative.UI.{
    Action,
    Adaptive,
    Composite,
    Display,
    Environment,
    Event,
    FormErrors,
    HotReload,
    HTMLRenderer,
    Navigation,
    Overlay,
    Services,
    Template,
    Theme,
    Widget,
    WidgetDef,
    Widgets
  }

  alias LiveViewNative.UI.Action.{Hotkey, Keymap}
  alias LiveViewNative.UI.App.RenderError

  @allowed_opts [:widgets, :title]

  @default_href "/live_view_native_ui/live_view_native_ui.css"

  # The core widget types with part actions and their parts
  # (docs/adr/R-034.md, D6).
  @part_action_types HTMLRenderer.__part_types__()

  @doc """
  Returns the widget tree to render for `assigns`.

  Return a `%LiveViewNative.UI.Widget{}` built with
  `LiveViewNative.UI.Widget.new/3`, or a `~LVN` template.
  """
  @callback widget_tree(assigns :: map()) ::
              Widget.t() | Phoenix.LiveView.Rendered.t()

  @doc """
  Returns the keymap whose `:web` hotkeys trigger `Button` actions, or `nil`.

  Optional. Keep the keymap in assigns and change it with
  `LiveViewNative.UI.Action.Keymap.remap/4`, `disable/3` and the other
  `Keymap` functions; the change applies on the next render. When this
  callback is not defined, or returns `nil`, the app renders exactly as it
  would without hotkeys. Any other value than `nil` or a keymap raises
  `ArgumentError`. See "Hotkeys" in the module documentation.
  """
  @callback keymap(assigns :: map()) :: Keymap.t() | nil

  @doc """
  Builds the widget for one item of the stream `stream_name`.

  Optional; needed only when the tree has a `ListView` with `stream` set
  (see "Streams" in the module documentation). `stream_name` is the
  `ListView`'s `stream` prop, `item` is one item as given to
  `Phoenix.LiveView.stream/4` or `stream_insert/4`, and `assigns` are the
  LiveView's assigns. Return a `%LiveViewNative.UI.Widget{}`. Its `id` is
  replaced by the stream's DOM id. Widgets inside it can't have events.
  """
  @callback list_item(stream_name :: String.t(), item :: term(), assigns :: map()) :: Widget.t()

  @optional_callbacks keymap: 1, list_item: 3

  @doc """
  Turns a LiveView into a UI App. See the module documentation for `opts`.

  Raises `ArgumentError` at compile time for an unknown option, a `:widgets`
  item that is not a widget definition, two items with the same type, a type
  that `LiveViewNative.UI.HTMLRenderer` cannot render, a blank `:title`, or
  when `use Phoenix.LiveView` has not been called first.
  """
  @spec __using__(keyword()) :: Macro.t()
  defmacro __using__(opts) do
    module = __CALLER__.module

    # The module body is not evaluated yet, so `@phoenix_live_opts` cannot be
    # read here. `use Phoenix.LiveView` imports `Phoenix.LiveView` (with its
    # `on_mount/1` macro) into the lexical environment, which can be checked.
    unless module && Keyword.has_key?(__CALLER__.macros, Phoenix.LiveView) do
      raise ArgumentError,
            "use LiveViewNative.UI.App must come after use Phoenix.LiveView in " <>
              inspect(module)
    end

    {widgets, title} = validate_opts!(opts, __CALLER__)

    title_hook =
      if title do
        quote do
          require Phoenix.LiveView
          Phoenix.LiveView.on_mount({LiveViewNative.UI.App, {:title, unquote(title)}})
        end
      end

    quote do
      @behaviour LiveViewNative.UI.App
      @lvn_ui_app %{widgets: unquote(widgets), title: unquote(title)}
      require Phoenix.LiveView
      Phoenix.LiveView.on_mount({LiveViewNative.UI.App, :events})
      unquote(title_hook)
      @before_compile LiveViewNative.UI.App
    end
  end

  @doc false
  @spec __before_compile__(Macro.Env.t()) :: Macro.t()
  defmacro __before_compile__(env) do
    if Module.defines?(env.module, {:render, 1}) do
      raise CompileError,
        file: env.file,
        line: env.line,
        description:
          "#{inspect(env.module)} uses LiveViewNative.UI.App, which defines render/1 for you; " <>
            "implement widget_tree/1 instead of render/1 and remove any colocated " <>
            ".html.heex template"
    end

    # Detected at compile time, so no `function_exported?/3` on every render.
    # Only a public `def` counts: a private `defp keymap/1` cannot be called
    # as `module.keymap/1` and is not the callback.
    keymap? = Module.defines?(env.module, {:keymap, 1}, :def)
    list_item? = Module.defines?(env.module, {:list_item, 3}, :def)

    # Internal extension point (docs/adr/R-063.md, Decision 3): a module
    # such as `LiveViewNative.UI.ScreenHost` sets `@lvn_ui_inner_wrap` to
    # `{module, function}`, and `__render__/2` passes the widget HTML
    # through `module.function(html, assigns)` before `wrap/2`.
    inner_wrap = Module.get_attribute(env.module, :lvn_ui_inner_wrap)

    unless is_nil(inner_wrap) or
             match?({m, f} when is_atom(m) and is_atom(f), inner_wrap) do
      raise ArgumentError,
            "@lvn_ui_inner_wrap in #{inspect(env.module)} must be nil or " <>
              "{module, function}, got: #{inspect(inner_wrap)}"
    end

    quote generated: true do
      @doc false
      Kernel.def(__lvn_ui_app__(), do: @lvn_ui_app)

      @doc false
      Kernel.def(__lvn_ui_has_keymap__(), do: unquote(keymap?))

      @doc false
      Kernel.def(__lvn_ui_has_list_item__(), do: unquote(list_item?))

      @doc false
      Kernel.def(__lvn_ui_inner_wrap__(), do: unquote(Macro.escape(inner_wrap)))

      @doc false
      Kernel.def(render(assigns), do: LiveViewNative.UI.App.__render__(__MODULE__, assigns))
    end
  end

  @doc false
  @spec on_mount(:events | {:title, String.t()}, term(), term(), Phoenix.LiveView.Socket.t()) ::
          {:cont, Phoenix.LiveView.Socket.t()}
  def on_mount(:events, _params, _session, socket) do
    socket =
      socket
      |> assign(:lvn_environment, Environment.default())
      |> Phoenix.LiveView.attach_hook(
        :lvn_ui_events,
        :handle_event,
        &LiveViewNative.UI.App.__handle_event__/3
      )

    # Runs queued commands and turns service results into events
    # (docs/adr/R-040.md, D2). Commands never run before the view connects.
    socket =
      if Phoenix.LiveView.connected?(socket) do
        Phoenix.LiveView.attach_hook(
          socket,
          :lvn_services,
          :handle_info,
          &LiveViewNative.UI.App.__services_info__/2
        )
      else
        socket
      end

    if HotReload.enabled?() and Phoenix.LiveView.connected?(socket),
      do: hot_reload_mount(socket),
      else: {:cont, socket}
  end

  def on_mount({:title, title}, _params, _session, socket) do
    {:cont, assign_new(socket, :page_title, fn -> title end)}
  end

  # Hot reload (docs/adr/R-095.md, D4). Runs only while
  # `LiveViewNative.UI.HotReload` runs and the view is connected, so with
  # hot reload off the socket, the hooks and the HTML are unchanged.
  defp hot_reload_mount(socket) do
    view = socket.view
    HotReload.register(self(), %{id: socket.id, view: view, modules: hot_reload_modules(view)})

    notice =
      case socket.assigns[:flash] do
        %{} = flash -> Phoenix.Flash.get(flash, :lvn_hot_reload)
        _none -> nil
      end

    socket =
      socket
      |> assign(:lvn_hot_reload, HotReload.status())
      |> assign(:lvn_hot_reload_notice, if(is_binary(notice), do: {notice, 0}))
      |> Phoenix.LiveView.attach_hook(
        :lvn_hot_reload,
        :handle_info,
        &LiveViewNative.UI.App.__hot_reload_info__/2
      )

    socket = if notice, do: Phoenix.LiveView.clear_flash(socket, :lvn_hot_reload), else: socket

    # A view that was connected before a restart and rejoins with the same
    # id goes to the start path (docs/adr/R-095.md, Option 4B).
    case HotReload.take_pending_restart(socket.id) do
      {:ok, text} -> {:halt, restart_navigate(socket, text, HotReload.start_path())}
      :error -> {:cont, socket}
    end
  end

  defp restart_navigate(socket, text, start) do
    socket
    |> Phoenix.LiveView.put_flash(:lvn_hot_reload, text)
    |> Phoenix.LiveView.push_navigate(to: start, replace: true)
  end

  # The modules a view uses, so a restart happens when one is removed: the
  # view, and for a screen host its screens, plus its widget definitions.
  defp hot_reload_modules(view) do
    screens =
      if function_exported?(view, :__lvn_ui_screen_host__, 0),
        do: view.__lvn_ui_screen_host__().screens,
        else: []

    Enum.uniq([view | screens ++ view.__lvn_ui_app__().widgets])
  end

  @doc false
  # The `:handle_info` hook attached while hot reload runs. A new status
  # is assigned, which re-renders the view in its own process with the new
  # code; nothing else in the socket changes. A restart sends the view to
  # the start path with fresh state.
  @spec __hot_reload_info__(term(), Phoenix.LiveView.Socket.t()) ::
          {:cont | :halt, Phoenix.LiveView.Socket.t()}
  def __hot_reload_info__({:lvn_hot_reload, %HotReload.Status{} = status}, socket) do
    socket = assign(socket, :lvn_hot_reload, status)

    socket =
      case status.notice do
        {:fixed, _generation} ->
          assign(socket, :lvn_hot_reload_notice, {"Compile error fixed", notice_key(socket)})

        nil ->
          socket
      end

    {:halt, socket}
  end

  def __hot_reload_info__({:lvn_hot_reload_restart, text, start}, socket)
      when is_binary(text) and is_binary(start) do
    _ = HotReload.take_pending_restart(socket.id)
    {:halt, restart_navigate(socket, text, start)}
  end

  def __hot_reload_info__(_message, socket), do: {:cont, socket}

  # The navigation count a notice belongs to: a screen host shows it until
  # the next navigation, which announces the new screen instead.
  defp notice_key(socket) do
    if function_exported?(socket.view, :__lvn_ui_screen_host__, 0),
      do: LiveViewNative.UI.ScreenHost.__navigation_count__(socket.assigns)
  end

  # -- services (docs/adr/R-040.md) -------------------------------------------------

  @doc """
  Queues a `LiveViewNative.UI.Command` for an App that is a single
  LiveView, and returns the socket. The command runs once the current
  callback (`mount/3`, `handle_event/3`, `handle_info/2` or
  `handle_params/3`) has returned, and its result reaches
  `handle_event/3` under the command's `reply` name. See "Services" in the
  module documentation.

      def handle_event("import", _event, socket) do
        {:ok, open} = Command.open_file(id: "import", reply: "imported", title: "Import notes")
        {:noreply, LiveViewNative.UI.App.command(socket, open)}
      end

  Before the LiveView is connected (the first, static render) the command
  is dropped and logged at `:debug`; the connected mount runs the same code
  again. Must be called in the LiveView's own process. Raises
  `ArgumentError` when `command` is not a `%LiveViewNative.UI.Command{}`.
  """
  @spec command(Phoenix.LiveView.Socket.t(), LiveViewNative.UI.Command.t()) ::
          Phoenix.LiveView.Socket.t()
  def command(%Phoenix.LiveView.Socket{} = socket, %LiveViewNative.UI.Command{} = command),
    do: __command__(socket, command, nil)

  def command(socket, command) do
    raise ArgumentError,
          "command/2 expects a socket and a %LiveViewNative.UI.Command{}, got: " <>
            "#{inspect(socket)} and #{inspect(command)}"
  end

  @doc false
  # Queues `command` with the screen path it came from (`nil` for the App
  # itself). Used by `command/2` and `LiveViewNative.UI.ScreenHost`.
  @spec __command__(Phoenix.LiveView.Socket.t(), LiveViewNative.UI.Command.t(), [atom()] | nil) ::
          Phoenix.LiveView.Socket.t()
  def __command__(socket, %LiveViewNative.UI.Command{} = command, origin) do
    if Phoenix.LiveView.connected?(socket) do
      queue = socket.private[:lvn_command_queue] || []
      if queue == [], do: send(self(), {:lvn_run_commands, make_ref()})
      Phoenix.LiveView.put_private(socket, :lvn_command_queue, queue ++ [{origin, command}])
    else
      Logger.debug(
        "#{inspect(socket.view)} dropped a #{command.kind} command before the LiveView connected"
      )

      socket
    end
  end

  @doc false
  # The `:handle_info` hook attached by `on_mount(:events, ...)` on a
  # connected view. Runs the queued commands in order, and turns
  # `{:lvn_service, ref, result}` into a call of the `reply` handler. Any
  # other message continues to the app's own `handle_info/2`.
  @spec __services_info__(term(), Phoenix.LiveView.Socket.t()) ::
          {:cont | :halt, Phoenix.LiveView.Socket.t()}
  def __services_info__({:lvn_run_commands, ref}, socket) when is_reference(ref) do
    queue = socket.private[:lvn_command_queue] || []
    socket = Phoenix.LiveView.put_private(socket, :lvn_command_queue, [])

    socket =
      Enum.reduce(queue, socket, fn {origin, command}, socket ->
        {:ok, ref} = Services.run(command, reply_to: self())
        track_command(socket, ref, command, origin)
      end)

    {:halt, socket}
  end

  def __services_info__({:lvn_service, ref, result}, socket) when is_reference(ref) do
    pending = socket.private[:lvn_services] || %{}

    case Map.fetch(pending, ref) do
      {:ok, %{command: command, origin: origin}} ->
        {outcome, keep?} =
          case Services.__resolve__(command, result) do
            {:deliver, event, keep?} -> {{:deliver, event}, keep?}
            {:drop, reason, keep?} -> {{:drop, reason}, keep?}
          end

        pending = if keep?, do: pending, else: Map.delete(pending, ref)
        socket = Phoenix.LiveView.put_private(socket, :lvn_services, pending)

        if Services.__dialog_closed__?(command, result), do: Services.dialog_closed()

        case outcome do
          {:deliver, event} ->
            case dedupe_hotkey(socket, menu_action(command, event), :menu) do
              {:run, socket} ->
                {:halt, deliver_service_event(socket, origin, command.reply, event)}

              {:halt, socket} ->
                {:halt, socket}
            end

          {:drop, reason} when reason in [:disabled, :unknown_action] ->
            # Never the value or a label: only the command and the reason.
            Logger.warning(
              "#{inspect(socket.view)} ignored a #{command.kind} selection " <>
                "for #{inspect(command.id)} (#{inspect(reason)})"
            )

            {:halt, socket}

          {:drop, _reason} ->
            {:halt, socket}
        end

      :error ->
        # A late result for a replaced menu, or a notification without
        # `reply`.
        {:halt, socket}
    end
  end

  def __services_info__(_message, socket), do: {:cont, socket}

  # The action of a native menu selection, for the duplicate check of
  # `dedupe_hotkey/3`: `{:ok, id}` with the `Action.id` atom from the stored
  # command (never an atom built from the result), or `true` for anything
  # that is not a menu selection. A mouse selection cannot be told apart
  # from an accelerator, so every menu selection counts.
  defp menu_action(%{kind: :set_menu, params: %{menus: menus}}, %Event{
         widget_type: "MenuItem",
         widget_id: widget_id
       }) do
    case Enum.find(
           Enum.flat_map(menus, & &1.items),
           &(match?(%Action{}, &1) and
               Atom.to_string(&1.id) == widget_id)
         ) do
      %Action{id: id} -> {:ok, id}
      nil -> true
    end
  end

  defp menu_action(_command, _event), do: true

  # Remembers what a result belongs to. The latest `set_menu`/`set_tray`
  # of this LiveView replaces the earlier one, and `clear_*` forgets it.
  defp track_command(socket, ref, command, origin) do
    pending = socket.private[:lvn_services] || %{}

    pending =
      case command.kind do
        # A `clear_*` entry only waits for a failure that never comes on
        # success, so the next menu or tray command forgets it too.
        kind when kind in [:set_menu, :clear_menu] -> drop_kind(pending, [:set_menu, :clear_menu])
        kind when kind in [:set_tray, :clear_tray] -> drop_kind(pending, [:set_tray, :clear_tray])
        _other -> pending
      end

    pending =
      if command.reply != nil,
        do: Map.put(pending, ref, %{command: command, origin: origin}),
        else: pending

    Phoenix.LiveView.put_private(socket, :lvn_services, pending)
  end

  defp drop_kind(pending, kinds) do
    pending |> Enum.reject(fn {_ref, entry} -> entry.command.kind in kinds end) |> Map.new()
  end

  defp deliver_service_event(socket, origin, reply, event) when is_list(origin) do
    LiveViewNative.UI.ScreenHost.__service_event__(origin, reply, event, socket)
  end

  defp deliver_service_event(socket, nil, reply, event) do
    case call_handle_event(socket.view, reply, event, socket) do
      {:halt, socket} -> socket
      # There is no client push to reply to.
      {:halt, _reply, socket} -> socket
    end
  end

  @doc false
  # The `:handle_event` hook attached by `on_mount(:events, ...)`. See
  # "Events" in the module documentation.
  @spec __handle_event__(String.t(), term(), Phoenix.LiveView.Socket.t()) ::
          {:cont, Phoenix.LiveView.Socket.t()}
          | {:halt, Phoenix.LiveView.Socket.t()}
          | {:halt, map(), Phoenix.LiveView.Socket.t()}
  def __handle_event__("lvn:environment", params, socket) do
    module = socket.view

    case environment_from_payload(params) do
      {:ok, environment} ->
        current = socket.assigns[:lvn_environment] || Environment.default()

        if Environment.compare_key(environment) == Environment.compare_key(current) do
          {:halt, %{}, socket}
        else
          {:halt, %{}, assign(socket, :lvn_environment, environment)}
        end

      {:error, field} ->
        # Never the payload or any of its values (docs/adr/R-093.md, D8).
        Logger.warning("#{inspect(module)} ignored an lvn:environment event (invalid #{field})")
        {:halt, %{}, socket}
    end
  end

  # The "Hide" button of the hot reload compile error panel and its hotkey
  # (docs/adr/R-095.md, D4 and D5). A hotkey message passes only with the
  # current effective hotkey of the hide action, like `:stale_hotkey`.
  def __handle_event__("lvn:hot_reload_hide", params, socket) do
    module = socket.view

    case socket.assigns[:lvn_hot_reload] do
      %HotReload.Status{error: %{id: id}} ->
        if hide_hotkey_ok?(params, module, socket.assigns) do
          {:halt, %{}, assign(socket, :lvn_hot_reload_hidden, id)}
        else
          {:halt, socket} = reject(module, :stale_hotkey, "lvn:hot_reload_hide", params, socket)
          {:halt, %{}, socket}
        end

      _no_error ->
        {:halt, %{}, socket}
    end
  end

  def __handle_event__(event, params, socket)
      when is_map(params) and is_map_key(params, "lvn_widget") do
    module = socket.view
    %{widgets: widgets} = module.__lvn_ui_app__()
    {tree, keymap} = resolved_tree!(module, socket.assigns)

    case Event.decode(tree, widgets, params) do
      {:ok, ^event, %Event{} = payload} ->
        overlay = check_overlay(tree, payload)
        selection = check_selection(tree, payload)

        cond do
          overlay != :ok ->
            {:error, reason} = overlay
            reject(module, reason, event, params, socket)

          # A control inside hidden content, such as an `AnimatedOpacity`
          # at opacity 0, is inert: it cannot be clicked or fired by a
          # hotkey (docs/adr/R-033.md, D7).
          WidgetDef.hidden_in_tree?(tree, payload.widget_id, widgets) ->
            reject(module, :inert, event, params, socket)

          selection != :ok ->
            {:error, reason} = selection
            reject(module, reason, event, params, socket)

          true ->
            case hotkey_ok?(params, tree, keymap, {payload, widgets}) do
              false ->
                reject(module, :stale_hotkey, event, params, socket)

              hotkey ->
                with {:run, socket} <- dedupe_hotkey(socket, hotkey, :web_hotkey) do
                  if payload.widget_type == "Form",
                    do: submit_form(module, event, payload, tree, socket),
                    else: call_handle_event(module, event, payload, socket)
                end
            end
        end

      {:ok, _other_handler, _payload} ->
        reject(module, :unbound_event, event, params, socket)

      {:error, reason} ->
        reject(module, reason, event, params, socket)
    end
  end

  def __handle_event__(_event, _params, socket), do: {:cont, socket}

  # The `LvnEnvironment` payload, `%{"width" => n, "input" => "touch" |
  # "pointer"}`. The input is mapped with a literal `case`, so no atom is
  # created from client data. Other keys are ignored, for shells that may
  # send more. Returns the invalid field on error.
  defp environment_from_payload(%{} = params) do
    input =
      case params["input"] do
        "touch" -> :touch
        "pointer" -> :pointer
        _other -> :invalid
      end

    case Environment.new(width: params["width"], input: input) do
      {:ok, environment} -> {:ok, environment}
      {:error, %{field: field}} -> {:error, field}
    end
  end

  defp environment_from_payload(_params), do: {:error, :payload}

  # A message without `"lvn_hotkey"` is a click and always passes (`true`).
  # A hotkey message passes (`{:ok, action_id}`) only when the hotkey it
  # claims is the current effective hotkey of the widget's action on the
  # current platform (`Action.current_platform/0`, docs/adr/R-064.md, D7),
  # so a message sent before a remap, or a forged one, never runs the
  # handler (`false`).
  defp hotkey_ok?(params, _tree, _keymap, _event) when not is_map_key(params, "lvn_hotkey"),
    do: true

  # A disabled action fails too. For buttons and toggles that changes
  # nothing, because a disabled action already disables them and decoding
  # rejects first; a `Form` has no disabled state (docs/adr/R-028.md, D6).
  # The action is read from the prop the event's `part:` names, for example
  # a `Chip`'s `delete_action` for `on_delete` (docs/adr/R-032.md, D6).
  defp hotkey_ok?(
         %{"lvn_hotkey" => claimed} = params,
         tree,
         %Keymap{} = keymap,
         {%Event{widget_id: widget_id} = payload, widgets}
       )
       when is_binary(claimed) do
    with %Widget{props: props} = widget <- action_widget(tree, widget_id, params),
         action when is_binary(action) <- Map.get(props, action_prop(widget, payload, widgets)),
         {:ok, id} <- HTMLRenderer.__resolve_action__(keymap, action),
         {:ok, %{enabled: true}} <- Keymap.action(keymap, id),
         %Hotkey{} = hotkey <- Keymap.hotkey(keymap, id, Action.current_platform()),
         true <- Hotkey.to_aria(hotkey) == claimed do
      {:ok, id}
    else
      _ -> false
    end
  end

  defp hotkey_ok?(_params, _tree, _keymap, _event), do: false

  # Exactly one trigger per key press (docs/adr/R-064.md, D8). On desktop
  # one press can arrive twice: as a native menu accelerator (`:menu`) and
  # through the `LvnHotkeys` hook (`:web_hotkey`). The last hotkey-like
  # event is kept as `{action_id, source, at_ms}`; an event for the same
  # action from the other source within `:hotkey_dedupe_ms` (default 300)
  # is dropped. Clicks (`true`) never touch the state. Returns `{:run,
  # socket}` or `{:halt, socket}`.
  defp dedupe_hotkey(socket, true, _source), do: {:run, socket}

  defp dedupe_hotkey(socket, {:ok, id}, source) do
    now = hotkey_now()
    window = Application.get_env(:live_view_native, :hotkey_dedupe_ms, 300)

    case socket.private[:lvn_last_hotkey] do
      {^id, other, at} when other != source and now - at <= window ->
        # Neither the hotkey nor the label: only the source and the reason.
        Logger.debug("#{inspect(socket.view)} dropped a #{source} event (:duplicate_hotkey)")
        {:halt, Phoenix.LiveView.put_private(socket, :lvn_last_hotkey, nil)}

      _other ->
        {:run, Phoenix.LiveView.put_private(socket, :lvn_last_hotkey, {id, source, now})}
    end
  end

  defp hotkey_now do
    {module, fun} =
      Application.get_env(:live_view_native, :hotkey_clock, {System, :monotonic_time})

    apply(module, fun, [:millisecond])
  end

  # The prop of `widget` that holds the action of the decoded event. The
  # event was matched against the declared events, so no atom is created
  # from the client's string.
  defp action_prop(%Widget{type: type}, %Event{event: event}, widgets) do
    case Enum.find(widgets, &(&1.__widget_def__().type == type)) do
      nil -> :action
      module -> Display.action_prop(module.__widget_def__().events, event)
    end
  end

  # The widget whose `action` a hotkey message claims: the widget itself,
  # or for a `TabBar`, `BottomNavigationBar` or `Drawer` the item whose
  # `value` the message carries (docs/adr/R-030.md, D7), or for a `Dialog`
  # the `DialogAction` whose `value` it carries (docs/adr/R-031.md, D6). A
  # `Snackbar` carries its own `action`.
  defp action_widget(tree, widget_id, params) do
    case find_widget(tree, widget_id) do
      %Widget{type: "Dialog"} = dialog ->
        case Overlay.action(dialog, params["value"]) do
          {:ok, action} -> action
          :error -> nil
        end

      %Widget{type: type} = bar when is_binary(type) ->
        if type in Navigation.bar_types() do
          case Navigation.item(bar, params["value"]) do
            {:ok, item} -> item
            :error -> nil
          end
        else
          bar
        end

      other ->
        other
    end
  end

  # An `on_select` of a bar must carry the `value` of one of its enabled
  # items; anything else is rejected like a forged event, before the
  # hotkey check (docs/adr/R-030.md, D7).
  defp check_selection(tree, %Event{event: :on_select, widget_type: type} = payload)
       when is_binary(type) do
    if type in Navigation.bar_types() do
      case find_widget(tree, payload.widget_id) do
        %Widget{} = bar -> Navigation.check_selection(bar, payload.value)
        nil -> {:error, :invalid_value}
      end
    else
      :ok
    end
  end

  defp check_selection(_tree, _payload), do: :ok

  # An event for a closed overlay, or for a widget behind an open modal, is
  # rejected like a forged one; so is a forged `on_result` value, an
  # `on_dismiss` of a dialog that can't be dismissed and an `on_action` of
  # a snackbar without an enabled action (docs/adr/R-031.md, D6). Runs
  # before `check_selection/2` and the hotkey check.
  defp check_overlay(tree, %Event{widget_id: id, widget_type: type} = payload) do
    with :ok <- Overlay.check_event(tree, id) do
      if type in Overlay.overlay_types() do
        case find_widget(tree, id) do
          %Widget{} = overlay -> Overlay.check_request(overlay, payload)
          nil -> :ok
        end
      else
        :ok
      end
    end
  end

  # A submit of a `Form` (docs/adr/R-028.md, D6). While the changeset is
  # invalid the app's handler never runs, whether the submit came from a
  # click, Enter, a hotkey or a forged message: the attempt is recorded
  # under the form's id, so its errors are shown from then on, and nothing
  # is logged, because a blocked submit is normal use. A delivered submit
  # clears the record.
  defp submit_form(module, event, %Event{widget_id: id} = payload, tree, socket) do
    submitted = Map.get(socket.assigns, :lvn_submitted_forms) || MapSet.new()

    valid? =
      case find_widget(tree, id) do
        %Widget{props: props} ->
          match?({:ok, %{valid?: true}}, FormErrors.status(Map.get(props, :changeset, %{})))

        nil ->
          false
      end

    if valid? do
      socket = assign(socket, :lvn_submitted_forms, MapSet.delete(submitted, id))
      call_handle_event(module, event, payload, socket)
    else
      {:halt, assign(socket, :lvn_submitted_forms, MapSet.put(submitted, id))}
    end
  end

  defp find_widget(%Widget{id: id} = widget, id), do: widget

  defp find_widget(%Widget{children: children}, id) do
    Enum.find_value(children, &find_widget(&1, id))
  end

  defp find_widget(_text, _id), do: nil

  defp call_handle_event(module, event, payload, socket) do
    case module.handle_event(event, payload, socket) do
      {:noreply, %Phoenix.LiveView.Socket{} = socket} ->
        {:halt, socket}

      {:reply, reply, %Phoenix.LiveView.Socket{} = socket} when is_map(reply) ->
        {:halt, reply, socket}

      other ->
        raise ArgumentError,
              "#{inspect(module)}.handle_event/3 must return {:noreply, socket} or " <>
                "{:reply, map, socket}, got: #{inspect(other)}"
    end
  end

  defp reject(module, reason, event, params, socket) do
    opts = [limit: 5, printable_limit: 100]

    # `params["value"]` is never logged: it can hold text the user typed.
    # `params["lvn_hotkey"]` is not logged either (docs/adr/R-061.md).
    Logger.warning(
      "#{inspect(module)} ignored a widget event (#{inspect(reason)}): " <>
        "lvn_widget=#{inspect(params["lvn_widget"], opts)} " <>
        "lvn_event=#{inspect(params["lvn_event"], opts)} " <>
        "handler=#{inspect(event, opts)}"
    )

    {:halt, socket}
  end

  @doc false
  @spec __render__(module(), map()) :: Phoenix.LiveView.Rendered.t()
  def __render__(module, assigns) do
    {filled, keymap, origins} = current_tree!(module, assigns)
    theme = theme!(module, assigns)
    {keymap, hot_reload} = hot_reload_render(module, assigns, keymap)
    opts = [keymap: keymap, environment: environment(assigns), theme: theme] ++ platform_opt()
    theme_attrs = HTMLRenderer.theme_attrs(theme)

    case HTMLRenderer.render(filled, opts) do
      {:ok, state} ->
        case HTMLRenderer.__segments__(state) do
          # No stream-mode ListView: exactly the output before R-022.
          [html] ->
            html
            |> inner_wrap(module, assigns)
            |> add_hot_reload(hot_reload)
            |> wrap(keymap, theme_attrs)

          segments ->
            segments
            |> stream_segments(module, assigns, keymap, {filled, theme})
            |> add_hot_reload_segments(hot_reload)
            |> stream_wrap(keymap, theme_attrs)
        end

      {:error, errors} ->
        # Errors inside a composite's built widgets point at the composite
        # (docs/adr/R-036.md, D3).
        raise RenderError, module: module, errors: Composite.locate_errors(errors, origins)
    end
  end

  # Streams (docs/adr/R-022.md, D4). Each `{:stream, info}` segment becomes
  # `%{attrs: attrs, stream: live_stream, render: fun}` for `lvn_segments/1`.
  defp stream_segments(segments, module, assigns, keymap, {tree, theme}) do
    if module.__lvn_ui_inner_wrap__() do
      [{:stream, info} | _] = Enum.filter(segments, &match?({:stream, _}, &1))

      stream_error!(module, :stream_in_screen, info, [
        "ListView #{inspect(info.id)} reads stream #{inspect(info.stream)}, but streams are " <>
          "not supported in screens yet (R-022); give the ListView static children"
      ])
    end

    Enum.map(segments, fn
      {:stream, info} ->
        stream = fetch_stream!(module, assigns, info)

        unless module.__lvn_ui_has_list_item__() do
          stream_error!(module, :missing_list_item, info, [
            "ListView #{inspect(info.id)} reads stream #{inspect(info.stream)}, but " <>
              "#{inspect(module)} defines no list_item/3; define list_item/3 in " <>
              "#{inspect(module)} to build each item of stream #{inspect(info.stream)}"
          ])
        end

        list_theme = list_theme(tree, theme, info.id) || theme

        %{
          attrs: info.attrs,
          stream: stream,
          render: &render_list_item(module, assigns, {keymap, list_theme}, info, &1, &2)
        }

      html ->
        html
    end)
  end

  # The stream named by the `stream` prop. Existing keys are compared as
  # strings, so no atom is created from the prop; LiveView's own keys
  # (`__changed__`, `__configured__`, `__ref__`) never match.
  defp fetch_stream!(module, assigns, info) do
    streams =
      case Map.get(assigns, :streams) do
        streams when is_map(streams) -> streams
        _none -> %{}
      end

    found =
      Enum.find_value(streams, fn {key, value} ->
        name = if is_atom(key), do: Atom.to_string(key)

        if name == info.stream and not String.starts_with?(name, "__") and
             is_struct(value, Phoenix.LiveView.LiveStream),
           do: value
      end)

    found ||
      stream_error!(module, :unknown_stream, info, [
        "ListView #{inspect(info.id)} reads stream #{inspect(info.stream)}, but " <>
          "assigns.streams has no such stream; call stream(socket, :#{info.stream}, items) " <>
          "in mount/3"
      ])
  end

  # The hotkey platform of `HTMLRenderer`: the build target
  # (docs/adr/R-064.md, D7). On `:web` the option is left out, so the call
  # is exactly the one before R-064.
  defp platform_opt do
    case Action.current_platform() do
      :web -> []
      platform -> [platform: platform]
    end
  end

  defp render_opts(keymap, theme), do: [keymap: keymap, theme: theme] ++ platform_opt()

  # One stream item: built by `list_item/3`, keyed by the stream's DOM id,
  # checked against the app's `:widgets`, rendered by `HTMLRenderer`.
  defp render_list_item(module, assigns, {keymap, theme}, info, dom_id, item) do
    %{widgets: widgets} = module.__lvn_ui_app__()

    result =
      case module.list_item(info.stream, item, assigns) do
        %Widget{} = widget ->
          # The DOM id is set on the item root before expansion, so a
          # composite item builds its inner ids from it (docs/adr/R-036.md).
          # The built root takes the DOM id too, because it is the `<li>`'s
          # content that keys the item.
          with {:ok, filled} <- WidgetDef.validate_tree(%{widget | id: dom_id}, widgets),
               {:ok, expanded, origins} <- Composite.expand_with_origins(filled, widgets) do
            expanded = %{expanded | id: dom_id}

            case HTMLRenderer.render_list_item(info.list, expanded, render_opts(keymap, theme)) do
              {:error, errors} -> {:error, Composite.locate_errors(errors, origins)}
              ok -> ok
            end
          end

        other ->
          {:error,
           [
             %{
               path: [],
               field: :type,
               reason: :not_a_widget,
               message: "expected a %LiveViewNative.UI.Widget{}, got: #{inspect(other)}"
             }
           ]}
      end

    case result do
      {:ok, html} ->
        Phoenix.HTML.raw(html)

      {:error, errors} ->
        stream_error!(
          module,
          :invalid_list_item,
          info,
          [
            "ListView #{inspect(info.id)}: #{inspect(module)}.list_item/3 returned an invalid " <>
              "widget for the item #{inspect(dom_id)} of stream #{inspect(info.stream)}; " <>
              "fix the errors below"
          ],
          errors
        )
    end
  end

  # Raises `RenderError` with one error that names the list's `id`,
  # followed by the `inner` errors of an invalid item.
  defp stream_error!(module, reason, info, message_parts, inner \\ []) do
    error = %{
      path: nil,
      field: :props,
      reason: reason,
      prop: :stream,
      id: info.id,
      message: Enum.join(message_parts)
    }

    raise RenderError, module: module, errors: [error | inner]
  end

  # Hot reload (docs/adr/R-095.md, D4 and D8). Without the `:lvn_hot_reload`
  # assign (hot reload off, a release, a disconnected render) it returns the
  # keymap unchanged and nothing to add, so the HTML is exactly as before.
  # Otherwise it returns the keymap with the Hide action while the compile
  # error panel is shown, the panel HTML, and for an app without screens
  # the `#lvn-announcer` live region with the current notice.
  defp hot_reload_render(module, assigns, keymap) do
    case assigns[:lvn_hot_reload] do
      %HotReload.Status{error: error} ->
        shown? = error != nil and error.id != assigns[:lvn_hot_reload_hidden]
        keymap = if shown?, do: hot_reload_keymap(keymap), else: keymap

        overlay =
          if shown?,
            do: HTMLRenderer.hot_reload_overlay(error, hotkey: hide_hotkey(keymap)),
            else: ""

        announcer =
          if module.__lvn_ui_inner_wrap__() do
            ""
          else
            text =
              case assigns[:lvn_hot_reload_notice] do
                {text, _key} when is_binary(text) -> text
                _none -> ""
              end

            HTMLRenderer.announcer(text)
          end

        {keymap, {overlay, announcer}}

      _off ->
        {keymap, nil}
    end
  end

  defp add_hot_reload(html, nil), do: html
  defp add_hot_reload(html, {overlay, announcer}), do: [overlay, html, announcer]

  # The first segment is always text; the announcer joins the last text
  # segment, or follows the last stream list as a text segment of its own.
  defp add_hot_reload_segments(segments, nil), do: segments

  defp add_hot_reload_segments([first | rest], {overlay, announcer}) do
    segments = [[overlay, first] | rest]

    case List.last(segments) do
      %{} -> segments ++ [announcer]
      last -> List.replace_at(segments, -1, [last, announcer])
    end
  end

  # The app keymap plus the Hide action (docs/adr/R-095.md, D5). An app
  # that has the action keeps its own hotkey, overrides and `enabled`. If
  # `Escape` is already taken in the app keymap, the action is added
  # without a hotkey, so no app hotkey changes.
  @doc false
  @spec __hot_reload_keymap__(Keymap.t() | nil) :: Keymap.t()
  def __hot_reload_keymap__(keymap), do: hot_reload_keymap(keymap)

  defp hot_reload_keymap(nil) do
    {:ok, keymap} = Keymap.new([HotReload.hide_action()])
    keymap
  end

  defp hot_reload_keymap(%Keymap{} = keymap) do
    hide = HotReload.hide_action()

    with :error <- Keymap.action(keymap, hide.id),
         {:ok, merged} <- merge_action(keymap, hide),
         {:ok, merged} <- Keymap.apply_overrides(merged, Keymap.overrides(keymap)) do
      merged
    else
      {:ok, _app_action} ->
        keymap

      {:error, _error} ->
        with {:ok, merged} <- merge_action(keymap, %{hide | hotkeys: %{}}),
             {:ok, merged} <- Keymap.apply_overrides(merged, Keymap.overrides(keymap)) do
          merged
        else
          _error -> keymap
        end
    end
  end

  defp merge_action(keymap, action), do: Keymap.new(Keymap.actions(keymap) ++ [action])

  # `{aria_keyshortcuts, hint}` of the Hide action, or `nil` when it has no
  # effective hotkey on the current platform or is disabled.
  defp hide_hotkey(keymap) do
    case Keymap.describe(keymap, HotReload.hide_action().id, Action.current_platform()) do
      %{enabled: true, aria_keyshortcuts: aria, hotkey_text: text} when is_binary(aria) ->
        {aria, text}

      _none ->
        nil
    end
  end

  defp hide_hotkey_ok?(params, _module, _assigns) when not is_map_key(params, "lvn_hotkey"),
    do: true

  defp hide_hotkey_ok?(%{"lvn_hotkey" => claimed}, module, assigns) when is_binary(claimed) do
    keymap = if module.__lvn_ui_has_keymap__(), do: keymap!(module, assigns)

    case keymap |> hot_reload_keymap() |> hide_hotkey() do
      {aria, _text} -> aria == claimed
      nil -> false
    end
  end

  defp hide_hotkey_ok?(_params, _module, _assigns), do: false

  defp inner_wrap(html, module, assigns) do
    case module.__lvn_ui_inner_wrap__() do
      nil -> html
      {mod, fun} -> apply(mod, fun, [html, assigns])
    end
  end

  @doc false
  # The tree event decoding uses, without the keymap: what `render/1`
  # shows, with only the chosen layout of each `Adaptive`. Read by
  # `LiveViewNative.UI.Test` (docs/adr/R-010.md, docs/adr/R-093.md).
  @spec __tree__(module(), map()) :: Widget.t()
  def __tree__(module, assigns) do
    {tree, _keymap} = resolved_tree!(module, assigns)
    tree
  end

  @doc false
  # The resolved `{tree, keymap}`. Read by `LiveViewNative.UI.Test`
  # (docs/adr/R-062.md, docs/adr/R-093.md).
  @spec __tree_and_keymap__(module(), map()) :: {Widget.t(), Keymap.t() | nil}
  def __tree_and_keymap__(module, assigns), do: resolved_tree!(module, assigns)

  # The environment of the last `"lvn:environment"` report, or the default
  # for assigns built by hand (docs/adr/R-093.md, D8).
  defp environment(assigns), do: assigns[:lvn_environment] || Environment.default()

  # The app theme (docs/adr/R-029.md, D6): the `:lvn_theme` assign, or the
  # default when it is absent or `nil`. Anything else is a programming
  # error. The message names the failing fields, never the values.
  defp theme!(module, assigns) do
    case assigns[:lvn_theme] do
      nil ->
        Theme.default()

      %Theme{} = theme ->
        case Theme.validate(theme) do
          :ok ->
            theme

          {:error, errors} ->
            raise ArgumentError,
                  "#{inspect(module)}: the :lvn_theme assign is not a valid " <>
                    "LiveViewNative.UI.Theme, invalid fields: " <>
                    "#{inspect(Enum.map(errors, & &1.field))}; build it with " <>
                    "LiveViewNative.UI.Theme.new/1"
        end

      _other ->
        raise ArgumentError,
              "#{inspect(module)}: the :lvn_theme assign must be nil or a " <>
                "%LiveViewNative.UI.Theme{}; build it with LiveViewNative.UI.Theme.new/1"
    end
  end

  # The theme in effect at the `ListView` with `id`, after the `Theme`
  # widgets above it, so the `Theme` widgets inside its stream items are
  # checked against the right parent. `nil` when no such list is found.
  defp list_theme(%Widget{type: "ListView", id: id}, theme, id), do: theme

  defp list_theme(%Widget{type: "Theme", props: props, children: children}, theme, id) do
    overrides = Map.get(props, :overrides, %{})

    case Theme.apply_widget(theme, overrides, Map.get(props, :brightness, :inherit)) do
      {:ok, applied} -> Enum.find_value(children, &list_theme(&1, applied, id))
      {:error, _errors} -> nil
    end
  end

  defp list_theme(%Widget{children: children}, theme, id),
    do: Enum.find_value(children, &list_theme(&1, theme, id))

  defp list_theme(_text, _theme, _id), do: nil

  # `current_tree!/2` with only the chosen layout of each `Adaptive`, so a
  # click or a hotkey always targets the widget on screen.
  defp resolved_tree!(module, assigns) do
    {tree, keymap, _origins} = current_tree!(module, assigns)

    case Adaptive.resolve(tree, environment(assigns)) do
      {:ok, resolved} -> {resolved |> FormErrors.resolve() |> Navigation.resolve(), keymap}
      {:error, errors} -> raise RenderError, module: module, errors: errors
    end
  end

  # The validated, default-filled tree for `assigns` and the app's keymap.
  # Shared by rendering and event decoding, so both see the same tree. A
  # button widget (`Button`, `ElevatedButton`, `TextButton`,
  # `OutlinedButton`, `IconButton`, `FloatingActionButton`) whose action is
  # disabled (`enabled: false`) is made
  # `disabled: true` here, once (docs/adr/R-061.md, A4). A `Form` with a
  # blocked submit and a changeset whose `:action` is `nil` gets a copy of
  # its changeset with `action: :submit`, so its errors are shown; the
  # app's assigns are never changed (docs/adr/R-028.md, D6).
  #
  # Composites are expanded here (docs/adr/R-036.md, D4), so rendering,
  # event decoding and the test hooks all see only the widgets they build.
  # The third element is the `Composite` origins, `%{}` without composites.
  defp current_tree!(module, assigns) do
    %{widgets: widgets} = module.__lvn_ui_app__()
    tree = module.widget_tree(assigns)

    case build_tree(module, tree, widgets) do
      {:ok, filled, origins} ->
        keymap = keymap!(module, assigns)

        filled =
          filled
          |> apply_disabled_actions(keymap)
          |> mark_submitted_forms(Map.get(assigns, :lvn_submitted_forms))

        {filled, keymap, origins}

      {:error, errors} ->
        raise RenderError, module: module, errors: errors
    end
  end

  defp keymap!(module, assigns) do
    if module.__lvn_ui_has_keymap__() do
      case module.keymap(assigns) do
        nil ->
          nil

        %Keymap{} = keymap ->
          keymap

        other ->
          raise ArgumentError,
                "#{inspect(module)}.keymap/1 must return a " <>
                  "%LiveViewNative.UI.Action.Keymap{} or nil, got: #{inspect(other)}"
      end
    end
  end

  defp mark_submitted_forms(tree, %MapSet{} = submitted) do
    if MapSet.size(submitted) == 0, do: tree, else: do_mark_submitted(tree, submitted)
  end

  defp mark_submitted_forms(tree, _none), do: tree

  defp do_mark_submitted(%Widget{type: "Form", id: id, props: props} = form, submitted) do
    form =
      case props do
        %{changeset: changeset} when is_map(changeset) ->
          if MapSet.member?(submitted, id) and Map.get(changeset, :action) == nil,
            do: %{form | props: %{props | changeset: Map.put(changeset, :action, :submit)}},
            else: form

        _other ->
          form
      end

    %{form | children: Enum.map(form.children, &do_mark_submitted(&1, submitted))}
  end

  defp do_mark_submitted(%Widget{children: children} = widget, submitted),
    do: %{widget | children: Enum.map(children, &do_mark_submitted(&1, submitted))}

  defp do_mark_submitted(text, _submitted), do: text

  defp apply_disabled_actions(tree, nil), do: tree

  # A `Snackbar` has no `disabled` prop, which would also reject its
  # `on_dismiss`; a disabled action sets `action_disabled` instead
  # (docs/adr/R-031.md, D1).
  defp apply_disabled_actions(
         %Widget{type: "Snackbar", props: %{action: action} = props} = widget,
         keymap
       )
       when is_binary(action) do
    with {:ok, id} <- HTMLRenderer.__resolve_action__(keymap, action),
         {:ok, %{enabled: false}} <- Keymap.action(keymap, id) do
      %{widget | props: Map.put(props, :action_disabled, true)}
    else
      _ -> widget
    end
  end

  # A widget whose definition declares part events with an action, such as
  # a `Chip` (docs/adr/R-032.md, D6) or a `GestureDetector`
  # (docs/adr/R-034.md, D6): a disabled `action` disables the whole widget,
  # and a disabled part action only its part button, through the part's
  # disabled prop. The children are visited too, because a
  # `GestureDetector` has one.
  defp apply_disabled_actions(%Widget{type: type, props: props} = widget, keymap)
       when is_map_key(@part_action_types, type) do
    flags =
      [action: :disabled] ++
        for {_event, action, disabled} <- Map.fetch!(@part_action_types, type),
            action != nil and disabled != nil,
            do: {action, disabled}

    props =
      Enum.reduce(flags, props, fn {action_key, flag}, props ->
        if action_disabled?(keymap, Map.get(props, action_key)),
          do: Map.put(props, flag, true),
          else: props
      end)

    recurse_disabled_actions(%{widget | props: props}, keymap)
  end

  # Any widget that may bind an action (`HTMLRenderer.__action_types__/0`:
  # the button widgets, `Checkbox`, `Switch`, `Radio`, `Form` and
  # `ListTile`) whose action is disabled and which has a `disabled` prop.
  # Those have no children with actions (a `ListTile` may hold a decorative
  # `Avatar`), so there is nothing to recurse into. A `Form` has no
  # `disabled` prop: it is never disabled, and the inputs inside it are
  # still visited (docs/adr/R-028.md, D6). Other widgets with an `action`
  # prop fall through to the next clause.
  defp apply_disabled_actions(
         %Widget{type: type, props: %{action: action} = props} = widget,
         keymap
       )
       when is_binary(action) and is_binary(type) do
    if type in HTMLRenderer.__action_types__() and is_map_key(props, :disabled) do
      with {:ok, id} <- HTMLRenderer.__resolve_action__(keymap, action),
           {:ok, %{enabled: false}} <- Keymap.action(keymap, id) do
        %{widget | props: %{props | disabled: true}}
      else
        _ -> widget
      end
    else
      recurse_disabled_actions(widget, keymap)
    end
  end

  defp apply_disabled_actions(%Widget{} = widget, keymap),
    do: recurse_disabled_actions(widget, keymap)

  defp apply_disabled_actions(text, _keymap), do: text

  defp action_disabled?(keymap, action) when is_binary(action) do
    with {:ok, id} <- HTMLRenderer.__resolve_action__(keymap, action),
         {:ok, %{enabled: false}} <- Keymap.action(keymap, id) do
      true
    else
      _ -> false
    end
  end

  defp action_disabled?(_keymap, _action), do: false

  defp recurse_disabled_actions(%Widget{children: children} = widget, keymap) do
    %{widget | children: Enum.map(children, &apply_disabled_actions(&1, keymap))}
  end

  @doc """
  Renders a `<link>` to the stylesheet that styles the widget HTML.

  `href` defaults to `"/live_view_native_ui/live_view_native_ui.css"`, the
  path that the `Plug.Static` line in the module documentation serves.

  ## Examples

      <LiveViewNative.UI.App.stylesheet />
      <LiveViewNative.UI.App.stylesheet href={~p"/assets/lvn.css"} />

  """
  @spec stylesheet(map()) :: Phoenix.LiveView.Rendered.t()
  attr(:href, :string,
    default: @default_href,
    doc: "the URL of the stylesheet"
  )

  def stylesheet(assigns) do
    ~H|<link rel="stylesheet" href={@href}>|
  end

  # Rendering

  # The validated tree with every composite expanded into the widgets it is
  # built from, and the origins that point errors at the composites
  # (docs/adr/R-036.md, D3 and D4).
  defp build_tree(_module, %Phoenix.LiveView.Rendered{} = rendered, widgets) do
    with {:ok, tree} <- Template.to_widget(rendered, widgets: widgets) do
      Composite.expand_with_origins(tree, widgets)
    end
  end

  defp build_tree(_module, %Widget{} = widget, widgets) do
    with {:ok, tree} <- WidgetDef.validate_tree(widget, widgets) do
      Composite.expand_with_origins(tree, widgets)
    end
  end

  defp build_tree(module, other, _widgets) do
    raise ArgumentError,
          "#{inspect(module)}.widget_tree/1 must return a %LiveViewNative.UI.Widget{} or " <>
            "a ~LVN template, got: #{inspect(other)}"
  end

  # Two literal templates, so each keeps a stable fingerprint. The hook
  # needs an `id`, and listens on `window`, so there is one fixed id
  # (docs/adr/R-061.md, A5). Every wrapper is followed by the hidden,
  # empty `#lvn-environment` element of the `LvnEnvironment` hook, a
  # sibling of `.lvn-app` and not part of the widget output
  # (docs/adr/R-093.md, D8). It has a fixed id, so one UI App per page.
  #
  # `theme_attrs` are `HTMLRenderer.theme_attrs/1` of the app theme
  # (docs/adr/R-029.md, D6), after the static attributes. For the default
  # theme the list is empty and the templates of earlier items are used, so
  # the output and its static parts are unchanged. A themed page uses a
  # template with the attributes, so the first switch away from the default
  # theme sends new statics once; LiveView still patches the DOM in place.
  defp wrap(html, nil, []) do
    assigns = %{__changed__: nil, html: Phoenix.HTML.raw(html)}

    ~H|<div class="lvn-app">{@html}</div><div id="lvn-environment" phx-hook="LvnEnvironment" hidden></div>|
  end

  defp wrap(html, %Keymap{}, []) do
    assigns = %{__changed__: nil, html: Phoenix.HTML.raw(html)}

    ~H|<div class="lvn-app" id="lvn-app" phx-hook="LvnHotkeys">{@html}</div><div id="lvn-environment" phx-hook="LvnEnvironment" hidden></div>|
  end

  defp wrap(html, nil, theme_attrs) do
    assigns = %{__changed__: nil, html: Phoenix.HTML.raw(html), theme_attrs: theme_attrs}

    ~H|<div class="lvn-app" {@theme_attrs}>{@html}</div><div id="lvn-environment" phx-hook="LvnEnvironment" hidden></div>|
  end

  defp wrap(html, %Keymap{}, theme_attrs) do
    assigns = %{__changed__: nil, html: Phoenix.HTML.raw(html), theme_attrs: theme_attrs}

    ~H|<div class="lvn-app" id="lvn-app" phx-hook="LvnHotkeys" {@theme_attrs}>{@html}</div><div id="lvn-environment" phx-hook="LvnEnvironment" hidden></div>|
  end

  # The same two wrappers for a tree with stream lists (docs/adr/R-022.md,
  # D4). The widget HTML is split into segments, and each stream-mode
  # `ListView` is a real `phx-update="stream"` container, so LiveView sends
  # only stream inserts, deletes and resets.
  defp stream_wrap(segments, nil, []) do
    assigns = %{__changed__: nil, segments: segments}

    ~H|<div class="lvn-app"><.lvn_segments segments={@segments} /></div><div id="lvn-environment" phx-hook="LvnEnvironment" hidden></div>|
  end

  defp stream_wrap(segments, %Keymap{}, []) do
    assigns = %{__changed__: nil, segments: segments}

    ~H|<div class="lvn-app" id="lvn-app" phx-hook="LvnHotkeys"><.lvn_segments segments={@segments} /></div><div id="lvn-environment" phx-hook="LvnEnvironment" hidden></div>|
  end

  defp stream_wrap(segments, nil, theme_attrs) do
    assigns = %{__changed__: nil, segments: segments, theme_attrs: theme_attrs}

    ~H|<div class="lvn-app" {@theme_attrs}><.lvn_segments segments={@segments} /></div><div id="lvn-environment" phx-hook="LvnEnvironment" hidden></div>|
  end

  defp stream_wrap(segments, %Keymap{}, theme_attrs) do
    assigns = %{__changed__: nil, segments: segments, theme_attrs: theme_attrs}

    ~H|<div class="lvn-app" id="lvn-app" phx-hook="LvnHotkeys" {@theme_attrs}><.lvn_segments segments={@segments} /></div><div id="lvn-environment" phx-hook="LvnEnvironment" hidden></div>|
  end

  # One text segment, the stream list after it (if any), then the rest,
  # recursively, so each level is a `Rendered` and the stream comprehension
  # is never nested in another comprehension. The text segments are raw
  # and may hold an unclosed tag; LiveView joins statics and dynamics into
  # one string before it parses them.
  defp lvn_segments(%{segments: [html | rest]}) do
    {list, rest} =
      case rest do
        [list | rest] -> {list, rest}
        [] -> {nil, []}
      end

    assigns = %{__changed__: nil, html: Phoenix.HTML.raw(html), list: list, rest: rest}

    ~H|{@html}<ul :if={@list} {@list.attrs}><li :for={{dom_id, item} <- @list.stream} id={dom_id} class="lvn-list-view__item">{@list.render.(dom_id, item)}</li></ul><.lvn_segments :if={@rest != []} segments={@rest} />|
  end

  # Compile-time option checks

  defp validate_opts!(opts, caller) do
    unless is_list(opts) and Keyword.keyword?(opts) do
      raise ArgumentError,
            "use LiveViewNative.UI.App expects a keyword list of options, got: " <>
              Macro.to_string(opts)
    end

    case Keyword.keys(opts) -- @allowed_opts do
      [] ->
        :ok

      [key | _] ->
        raise ArgumentError,
              "use LiveViewNative.UI.App got the unknown option #{inspect(key)}, " <>
                "allowed options are: #{inspect(@allowed_opts)}"
    end

    widgets =
      case Keyword.fetch(opts, :widgets) do
        {:ok, list} -> expand_widgets!(list, caller)
        :error -> Widgets.core()
      end

    check_widgets!(widgets)

    {widgets, check_title!(Keyword.get(opts, :title))}
  end

  defp expand_widgets!(list, caller) when is_list(list) do
    Enum.map(list, &Macro.expand(&1, caller))
  end

  defp expand_widgets!(other, _caller) do
    raise ArgumentError,
          "use LiveViewNative.UI.App expects :widgets to be a literal list of widget " <>
            "definition modules, got: #{Macro.to_string(other)}"
  end

  defp check_widgets!(widgets) do
    core_types = core_types()

    Enum.reduce(widgets, %{}, fn module, seen ->
      check_widget!(module)
      type = module.__widget_def__().type
      composite? = WidgetDef.composite?(module)

      # A composite is expanded into core widgets before rendering, so it
      # needs its own type name (docs/adr/R-036.md, D4).
      if composite? and type in core_types do
        core = Enum.find(Widgets.core(), &(&1.__widget_def__().type == type))

        raise ArgumentError,
              "use LiveViewNative.UI.App: #{inspect(module)} in :widgets is a composite with " <>
                "type #{inspect(type)}, which is the type of the core widget " <>
                "#{inspect(core)}; give the composite its own type name"
      end

      unless composite? or type in core_types do
        raise ArgumentError,
              "use LiveViewNative.UI.App: #{inspect(module)} in :widgets declares type " <>
                "#{inspect(type)}, but LiveViewNative.UI.HTMLRenderer renders only the types " <>
                "#{inspect(core_types)}"
      end

      case Map.fetch(seen, type) do
        {:ok, other} ->
          raise ArgumentError,
                "use LiveViewNative.UI.App: #{inspect(other)} and #{inspect(module)} in " <>
                  ":widgets both define type #{inspect(type)}, pass only one of them"

        :error ->
          Map.put(seen, type, module)
      end
    end)

    :ok
  end

  defp check_widget!(module) do
    unless is_atom(module) and match?({:module, _}, Code.ensure_compiled(module)) and
             function_exported?(module, :__widget_def__, 0) do
      raise ArgumentError,
            "use LiveViewNative.UI.App: #{format_item(module)} in :widgets is not a widget " <>
              "definition, add `use LiveViewNative.UI.WidgetDef, type: ...` to it"
    end
  end

  defp format_item(module) when is_atom(module), do: inspect(module)
  defp format_item(ast), do: Macro.to_string(ast)

  defp core_types, do: Enum.map(Widgets.core(), & &1.__widget_def__().type)

  defp check_title!(nil), do: nil

  defp check_title!(title) when is_binary(title) do
    if String.trim(title) == "" do
      raise_title!(title)
    else
      title
    end
  end

  defp check_title!(title), do: raise_title!(title)

  defp raise_title!(title) do
    raise ArgumentError,
          "use LiveViewNative.UI.App expects :title to be non-blank text, because every page " <>
            "needs a title that describes it (WCAG 2.4.2), got: #{format_title(title)}"
  end

  defp format_title(title) when is_binary(title), do: inspect(title)
  defp format_title(ast), do: Macro.to_string(ast)
end
