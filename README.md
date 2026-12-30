# LiVieN (LiveView Native)

[![Elixir CI](https://github.com/lyskouski/elixir_liveview_native/actions/workflows/elixir.yml/badge.svg)](https://github.com/lyskouski/elixir_liveview_native/actions/workflows/elixir.yml)

## About

LiveView Native is a platform for building native applications using [Elixir](https://elixir-lang.org/) and [Phoenix LiveView](https://github.com/phoenixframework/phoenix_live_view). It allows a single LiveView to serve both web and non-web clients by transforming platform-specific template code into native UIs:

```elixir
# lib/my_app_web/live/hello_live.ex
defmodule MyAppWeb.HelloLive do
  use MyAppWeb, :live_view
  use MyAppNative, :live_view
end

# lib/my_app_web/live/hello_live_swiftui.ex
defmodule MyAppWeb.HelloLive.SwiftUI do
  use MyAppNative, [:render_component, format: :swiftui]

  def render(assigns, %{"target" => "watchos"}) do
    ~LVN"""
    <VStack>
      <Text>
        Hello WatchOS!
      </Text>
    </VStack>
    """
  end

  def render(assigns, _interface) do
    ~LVN"""
    <VStack>
      <Text>
        Hello SwiftUI!
      </Text>
    </VStack>
    """
  end
end
```

<!-- factory:roadmap:start -->
## Roadmap

### Required for every item

**Single code base.** An app is written once and built for the Web, Windows, Linux, macOS, Android and iOS from the same sources. Every item keeps this true:

- Screens, components, logic and tests contain no code for one platform. Differences are handled by the framework, or by an optional override that has a working default.
- A new component or feature works on every platform the project supports at that point, or reports `:unsupported` and leaves the screen usable.
- Tests describe what the app does, not how one platform shows it, so that the same scenarios can run on each platform.

**Accessibility.** Accessibility is part of "done", not a later phase. Every component and every action must meet [WCAG 2.1](https://www.w3.org/TR/WCAG21/) level AA on each platform it supports. An item that adds or changes a component or an action is finished only when tests prove the points that apply:

- **Screen readers:** the component exposes its role, name, value and state. Images and icons have a text alternative or are marked as decorative. Errors, progress and other status changes are announced without moving focus (1.1.1, 1.3.1, 4.1.2, 4.1.3).
- **Keyboard:** everything works without a pointer, in a logical focus order, with a visible focus indicator and no keyboard trap. Every gesture has a keyboard and a single-tap alternative (2.1.1, 2.1.2, 2.4.3, 2.4.7, 2.5.1).
- **Hotkeys:** every action can have a hotkey, which is shown to the user and exposed to screen readers. Hotkeys can be remapped and turned off, and a single-character hotkey is never active without that option (2.1.4).
- **Visual:** text contrast is at least 4.5:1, or 3:1 for large text and for interface parts. Color is never the only signal. Content works at 200% text size and 320 px width (1.4.1, 1.4.3, 1.4.4, 1.4.10, 1.4.11).

### Phase 1: Foundations and decisions

The architecture is written down and the platform-neutral widget tree exists. Developers can describe a screen with the existing `~LVN` sigil and get a validated widget tree they can inspect in tests.


### Phase 2: First thin app on the Web

A counter app with a text label and two buttons runs in the browser through Phoenix LiveView. Its widgets react to clicks and it has automated tests.


### Phase 3: Screen management (Kivy-like)

An app can hold several named screens, switch between them with transitions, keep a back history and run lifecycle callbacks. This works on the Web.


### Phase 4: Component library (Flutter-like)

A broad set of layout, input, navigation and feedback widgets with theming is available and rendered on the Web. A gallery app shows every widget.

- [ ] **R-024** Text and media: `Text` styles, `RichText` spans, `Image` (asset and network, fit modes) and an `Icon` widget with a bundled icon set, with tests
- [ ] **R-025** Buttons: `ElevatedButton`, `TextButton`, `OutlinedButton`, `IconButton` and `FloatingActionButton` with a disabled state, with event and rendering tests
- [ ] **R-026** Basic inputs: `TextField` (value, placeholder, obscure, on_change, on_submit), `Checkbox`, `Switch` and `Radio`, with event tests
- [ ] **R-027** Choice inputs: `Slider`, `Dropdown` and `DatePicker`, with event tests
- [ ] **R-028** Forms: a `Form` widget bound to an `Ecto.Changeset`-compatible map shows field errors and blocks submit while invalid, with tests
- [ ] **R-029** Theming: a `Theme` with color, typography and spacing tokens, light and dark variants, and inheritance down the tree, emitted as CSS variables by the HTML renderer, with tests
- [ ] **R-030** App structure widgets: `Scaffold`, `AppBar`, `BottomNavigationBar`, `Drawer` and `TabBar` that drive a ScreenManager, with navigation tests
- [ ] **R-031** Overlays: `Dialog`, `BottomSheet`, `Snackbar` and `Tooltip` opened and closed from server code, with tests for open, dismiss and result events
- [ ] **R-032** Display widgets: `Card`, `ListTile`, `Divider`, `Chip`, `Badge`, `Avatar`, `LinearProgress` and `CircularProgress`, with HTML renderer tests
- [ ] **R-033** Implicit animations: `AnimatedContainer`, `AnimatedOpacity` and `AnimatedSwitcher` with duration and curve props, rendered as CSS transitions and checked by tests
- [ ] **R-034** Gestures: `GestureDetector` with tap, double tap, long press and swipe events delivered through a LiveView JS hook, with server-side event tests
- [ ] **R-035** Accessibility audit of the library: a test runs `assert_accessible/1` on every widget in every state and checks theme color contrast against WCAG 2.1 AA, all gaps found are fixed, and `docs/accessibility.md` lists how each criterion is met
- [ ] **R-036** Custom composite widgets: users build new widgets from existing ones with validated props via `WidgetDef`, documented with a tested example
- [ ] **R-037** Gallery example: `examples/gallery` shows every widget on its own screen, and a test renders every gallery screen without errors

### Phase 5: Desktop (Linux, Windows, macOS)

The same apps, from the same sources, run in a native desktop window with menus and file dialogs. Linux builds and tests run in CI, while Windows and macOS packages are produced and checked by a person.

- [ ] **R-092** One project for all targets: an app declares its name, identifier, version, icon, start screen and permissions once, `mix ui.run` and `mix ui.package` take the platform as an argument and build it from the same sources, and `LiveViewNative.UI.Target` tells the framework which platform is running, with `examples/counter` and `examples/screens` moved to this layout without changes to their screens
- [ ] **R-038** Local desktop runtime: `LiveViewNative.UI.Desktop` starts the app endpoint on a random loopback port with a per-launch secret token, and requests without the token are rejected in tests
- [ ] **R-039** Window backend: a `Window` module opens a `:wx` WebView window (title, size, min size, resizable) behind a behaviour, tested with a mock backend and skipped when `:wx` is missing
- [ ] **R-040** Desktop services: native menus, tray icon, open/save file dialogs and notifications exposed as commands from screens, tested through the mock backend
- [ ] **R-064** Desktop hotkeys: actions appear in native menus with their hotkeys, follow the platform's modifier keys, and do not override system or screen reader shortcuts, tested through the mock backend
- [ ] **R-041** Linux desktop counter: `examples/counter`, with the same sources as on the Web, opens in a desktop window, and a smoke test tagged `:desktop` passes under `xvfb-run` on Linux
- [ ] **R-042** Linux packaging: `mix ui.package linux` builds a self-contained release tarball with a `.desktop` file, verified by a CI job that builds and starts it headless
- [ ] **R-043** Windows packaging: `mix ui.package windows` builds a release that uses WebView2 and is checked on a Windows machine (needs a person)
- [ ] **R-044** macOS packaging: `mix ui.package macos` builds a signed and notarized `.app` bundle checked on a Mac (needs a person)

### Phase 6: Mobile (Android, iOS)

Mobile apps are offline first: Elixir, the app's assets and its data are on the phone, and a server is optional. The first step works the way NativePHP for Mobile started, with the app running on the device and shown in a WebView, so every existing widget is available at once. The WebView is served in-process and no network port is opened, as described in [ADR 0001](docs/adr/0001-architecture.md). The second step renders the same screens with native SwiftUI and Jetpack views on the same on-device runtime.

- [ ] **R-085** Mobile runtime: a script in `native/runtime` provides the Erlang/OTP runtime for Android and iOS with pinned versions and checksums, after the ADR compares building it with reusing the runtimes of the elixir-desktop project, and records app size, supported processors and the store rules it relies on, with the Android runtime verified on Linux
- [ ] **R-091** In-app transport: page and asset requests reach the Phoenix endpoint through an in-process adapter with `server: false`, and LiveView messages go through a `Phoenix.Socket.Transport` process and a JavaScript class passed as the `LiveSocket` `transport`, tested on Linux with the real Phoenix client in Node, including request bodies, sessions, reconnects and a check that no TCP port is open
- [ ] **R-086** On-device app: `LiveViewNative.UI.Mobile` starts the app on the transport from R-091, keeps data in the app's private directory, and handles pause, resume and low-memory events from the shell so that screens continue or rejoin without losing state, tested on Linux with a mock shell
- [ ] **R-087** Android shell: a Kotlin project in `native/android` contains the runtime and the compiled app, answers the WebView's requests in `shouldInterceptRequest`, and carries request bodies and LiveView messages over `addWebMessageListener` for the app's own origin only, `mix ui.package android` builds an installable debug APK on Linux, and a script starts the unchanged `examples/counter` in an emulator with the network off
- [ ] **R-089** Offline guarantee: a packaged app starts and works with no network, opens no network port, loads no remote asset, keeps the bridge closed to any other page, and returns to the same screen and state after the system has stopped it, checked by tests that fail on any outside request
- [ ] **R-088** iOS shell: a Swift project in `native/ios` does the same with `WKWebView`, a `WKURLSchemeHandler` for a custom scheme and script messages, and `mix ui.package ios` builds the app for the simulator and for a device (needs a person)
- [ ] **R-045** SwiftUI translator, core: layout, text, image, button and input widgets translate to SwiftUI client markup (`VStack`, `HStack`, `Text`, `Button`, `TextField`, `Toggle` and so on), verified by markup tests
- [ ] **R-046** SwiftUI translator, structure: ScreenManager, transitions, tab bars, dialogs and sheets translate to `NavigationStack`, `TabView`, `.sheet` and `.alert`, verified by markup tests
- [ ] **R-047** Jetpack translator, core: the same core widgets translate to Jetpack Compose client markup (`Column`, `Row`, `Text`, `Button`, `TextField`, `Switch` and so on), verified by markup tests
- [ ] **R-048** Jetpack translator, structure: ScreenManager, transitions, navigation bars, dialogs and bottom sheets translate to Jetpack client markup, verified by markup tests
- [ ] **R-065** Mobile accessibility: roles, names, values, states and hardware-keyboard hotkeys translate to SwiftUI accessibility modifiers and Jetpack Compose semantics, verified by markup tests, with gaps in the native clients documented
- [ ] **R-049** Platform overrides: widgets accept per-platform props and `platform={...}` blocks, always next to a default that works everywhere, with tests that each renderer picks only its own overrides and that a missing default is an error
- [ ] **R-050** Coverage matrix: a test renders every widget with every renderer, fails on undocumented gaps, and generates `docs/platform_support.md`
- [ ] **R-094** Single code base check: `mix ui.check` fails when a screen contains HTML, JavaScript, SwiftUI, Jetpack or `:wx` code, branches on a platform without a default, or uses a component or feature that a declared target does not support or declare as `:unsupported`, and it passes for every example app
- [ ] **R-051** Android native example: the counter and screens examples run in the Android emulator with native Jetpack views, served by the runtime inside the app and with the network off (needs a person)
- [ ] **R-052** iOS native example: the counter and screens examples run in the iOS simulator and on a device with native SwiftUI views, served by the runtime inside the app and with the network off (needs a person)
- [ ] **R-066** Screen reader check: the gallery and screens examples are used from start to finish with NVDA, VoiceOver (macOS and iOS), TalkBack and Orca, by keyboard where available, and the problems found become tickets (needs a person)

### Phase 7: Native components

An app can use device features through one Elixir API. The approach follows Kotlin Multiplatform's `expect`/`actual`: the shared contract is declared once, every platform supplies its own implementation, and an app can ask whether a feature is available before using it. On desktop and mobile, Elixir runs on the device and calls the feature locally, so it works offline. On the Web, the feature runs in the browser and the result is sent back to the Elixir server.

- [ ] **R-067** Native contract: `LiveViewNative.UI.Native` lets a component declare its API once and register one implementation per platform (Web, Linux, Windows, macOS, Android, iOS), compilation fails when a platform has neither an implementation nor an explicit `:unsupported`, and `supported?/2` and a mock implementation are covered by unit tests
- [ ] **R-068** Device bridge: a request and reply protocol over the LiveView socket carries calls, results, errors, timeouts and permission states (granted, denied, not asked) between a screen and the device, with a LiveView JS hook for the Web, the same protocol for the mobile shells, and tests for lost connections and late replies
- [ ] **R-069** Mobile bridge: the Android shell (R-087) and the iOS shell (R-088) answer bridge calls through a Kotlin and a Swift library that apps can extend, with Kotlin unit tests that run through Gradle on Linux and shared protocol fixtures checked by `mix test`
- [ ] **R-070** Vibration: `Haptics` offers success, warning, error and custom patterns through the Android vibrator, iOS feedback generators and the Web Vibration API where the browser has it, reports `:unsupported` on desktop and in other browsers, can be turned off by the user, and is never the only signal, with tests for each case
- [ ] **R-071** Local notifications on the Web and desktop: `Notifications` asks for permission, shows, updates and cancels a notification, and opens a given screen when it is activated, using a service worker on the Web and the services from R-040 on desktop, with tests through the bridge and the mock backend
- [ ] **R-072** Local notifications on mobile: the same API works on Android (channels, runtime permission) and iOS (`UNUserNotificationCenter`), and adds scheduling that also fires while the app is closed, while platforms that cannot schedule report `:unsupported`, with protocol and Kotlin tests
- [ ] **R-073** SQLite contract and desktop: `Store.SQLite` offers open, parameterized query, transaction and versioned migrations through one API that also fits a database kept in the browser, where answers arrive later, and stores the database in the user's data directory on desktop through `exqlite`, with one shared contract test suite that every later implementation must pass
- [ ] **R-074** SQLite on the Web: the official SQLite WebAssembly build keeps the database in the browser's private file system from a worker, with documented HTTP headers, a clear error when persistent storage is unavailable, and the shared contract tests run in a headless browser
- [ ] **R-075** SQLite on mobile: `exqlite` is built into the mobile runtime, the database is kept in the app's private directory, and the shared contract tests pass on the device, with optional encryption at rest decided in the ADR
- [ ] **R-090** Optional sync: `Store.Sync` records local changes while offline, sends them to a server when a connection returns, applies remote changes, resolves conflicts by a rule the app chooses, and shows and announces the connection state, with tests for repeated, reordered and conflicting changes
- [ ] **R-076** Mnesia store: `Store.Mnesia` offers tables that are scoped to a user, transactions, change subscriptions, backup and restore wherever Elixir runs, which is the device for desktop and mobile apps and the server for Web apps, and it keeps its data when an app is updated, renamed or stopped by the system, with tests, while the ADR records that browsers cannot run it
- [ ] **R-077** Biometric verification contract and Web: `Biometrics` reports availability, enrolls a device and verifies the user by signing a one-time server challenge, so the server never trusts a plain "yes" from the client, using WebAuthn with user verification on the Web, with a non-biometric fallback and tests for replayed, expired and forged answers
- [ ] **R-078** Biometric verification on mobile: Android `BiometricPrompt` with a Keystore key and iOS Face ID or Touch ID with a Secure Enclave key sign the same challenge, also unlock a local key so that protected data can be opened offline, and changed biometrics force a new enrollment, with protocol and Kotlin tests
- [ ] **R-079** Biometric verification on desktop: Windows Hello and macOS Touch ID implement the contract, and Linux uses `fprintd` where present and otherwise reports `:unsupported`, tested through the mock backend
- [ ] **R-080** Native example and matrix: `examples/native` shows every native component with its supported and unsupported states, and `docs/platform_support.md` lists each feature per platform, generated from the contracts and checked by a test
- [ ] **R-081** Platform CI, Web and Linux: a GitHub Actions workflow runs one set of UI scenarios, written once in `ci/scenarios` for all platforms, against `examples/native`, `examples/gallery` and `examples/screens` on every pull request, in Chromium, Firefox and WebKit and in the Linux desktop window under `xvfb-run`, covering navigation, hotkeys, `assert_accessible/1`, SQLite, notifications with permission granted and denied, and biometrics through a virtual WebAuthn authenticator, with the test steps kept in `ci/` scripts that also run locally and with screenshots and logs saved when a test fails
- [ ] **R-082** Platform CI, Windows and macOS: the same workflow builds the desktop package on `windows` and `macos` runners, starts it and runs the same UI scenarios in the real window, while Windows Hello and Touch ID use the mock backend because runners have no biometric hardware
- [ ] **R-083** Platform CI, Android: the workflow runs the Gradle unit tests, builds the example app and runs the shared scenarios in an Android emulator on a Linux runner with the network off, covering notifications, on-device SQLite, vibration requests, and successful and failed fingerprint checks simulated by the emulator
- [ ] **R-084** Platform CI, iOS: the workflow builds the Swift package and the example app on a `macos` runner and runs the shared scenarios through XCUITest in the iOS simulator with the network off, covering notifications, on-device SQLite, haptic requests, and successful and failed Face ID checks simulated by the simulator, without code signing

### Phase 8: Developer experience and release

A developer can generate a new cross-platform app and its screens from Mix tasks, follow the guides and install a published release.

- [ ] **R-053** Project generator: `mix ui.new my_app` creates one project with one screen that runs on the Web, desktop and mobile from the same sources, and passing tests, verified by a test that generates and compiles a project
- [ ] **R-054** Screen generator: `mix ui.gen.screen Settings` adds a screen module, registers it in the ScreenManager and adds a test, verified by generator tests
- [ ] **R-055** Desktop live reload: code changes reload the open desktop window in dev, tested through the mock window backend
- [ ] **R-056** Guides: getting started, screen management, component catalog and per-platform setup guides build with `mix docs` without warnings
- [ ] **R-057** README update: the README describes the new framework and links the guides, while the legacy LiveView Native usage stays documented in a separate guide
- [ ] **R-058** Hex release: publish the package and the generator archive to Hex (needs a person)
<!-- factory:roadmap:end -->

### Roadmap assumptions

These assumptions were made by the automated roadmap stage without human input:

- The package keeps the `live_view_native` name and its current API, so existing tests keep passing. New framework code goes under `LiveViewNative.UI`, and a rename is left for a person to decide.
- The Web is the first platform because it can be fully tested with `mix test` on Linux.
- Desktop uses a local Phoenix endpoint shown in an OTP `:wx` WebView window, so it reuses the HTML renderer. Fully native wxWidgets controls are out of scope.
- Installed apps are offline first. On mobile, as on desktop, Elixir runs inside the app and a server is optional. Mobile starts with the HTML renderer in a WebView that is served in-process, with no network port, and native SwiftUI and Jetpack rendering follows on the same on-device runtime.

## Getting started

LiVieN is a single library. Add it to a [Phoenix](https://hexdocs.pm/phoenix/up_and_running.html) app and write your UI as components in Elixir. No other LiveView Native packages are needed.

Apps run on the Web today. Desktop and mobile are on the [roadmap](#roadmap).

### 1. Create a Phoenix app

LiVieN currently works with Phoenix 1.7 and LiveView 1.0. Skip this step if you already have such an app.

```
$ mix archive.install hex phx_new 1.7.21
$ mix phx.new my_app --no-ecto
$ cd my_app
```

### 2. Add the library

In `mix.exs`:

```elixir
defp deps do
  [
    {:live_view_native, github: "lyskouski/elixir_liveview_native", branch: "main"},
    # ...
  ]
end
```

Then run `mix deps.get`.

### 3. Add the styles and hotkeys

Serve the stylesheet in `lib/my_app_web/endpoint.ex`, above the existing `plug Plug.Static`:

```elixir
plug Plug.Static,
  at: "/live_view_native_ui",
  from: {:live_view_native, "priv/static"},
  only: ~w(live_view_native_ui.css)
```

Link it before `</head>` in `lib/my_app_web/components/layouts/root.html.heex`:

```heex
<LiveViewNative.UI.App.stylesheet />
```

To let `SafeArea` see a phone's notch and system bars, add `viewport-fit=cover` to the viewport tag in the same file, and keep zoom allowed:

```heex
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
```

Register the browser hooks in `assets/js/app.js`. `LvnUiHooks` holds three: `LvnHotkeys` for hotkeys, `LvnScreen`, which moves focus when screens switch, and `LvnEnvironment`, which reports the window's width class and input type so `Adaptive` can pick a layout. Add the import, and add `hooks` to the existing `LiveSocket` options:

```javascript
import {Hooks as LvnUiHooks} from "../../deps/live_view_native/priv/static/live_view_native_ui.js"

let liveSocket = new LiveSocket("/live", Socket, {
  longPollFallbackMs: 2500,
  params: {_csrf_token: csrfToken},
  hooks: {...LvnUiHooks}
})
```

### 4. Write a screen

Create `lib/my_app_web/live/counter_live.ex`:

```elixir
defmodule MyAppWeb.CounterLive do
  use MyAppWeb, :live_view
  use LiveViewNative.UI.App, title: "Counter"

  import LiveViewNative.Component, only: [sigil_LVN: 2]
  alias LiveViewNative.UI.Event

  @impl Phoenix.LiveView
  def mount(_params, _session, socket), do: {:ok, assign(socket, count: 0)}

  @impl LiveViewNative.UI.App
  def widget_tree(assigns) do
    ~LVN"""
    <Column>
      <Text id="count">{@count}</Text>
      <Button id="increment" label="Add one" on_press="increment" />
    </Column>
    """
  end

  @impl Phoenix.LiveView
  def handle_event("increment", %Event{event: :on_press}, socket) do
    {:noreply, update(socket, :count, &(&1 + 1))}
  end
end
```

Add a route in `lib/my_app_web/router.ex`, next to `get "/", PageController, :home`:

```elixir
live "/counter", CounterLive
```

### 5. Run it

```
$ mix setup
$ mix phx.server
```

Open [localhost:4000/counter](http://localhost:4000/counter) and press "Add one".

The available components are `Column`, `Row`, `Text` and `Button`, and the box layout widgets `Container`, `Padding`, `Center`, `Align`, `SizedBox`, `Spacer`, `Expanded` and `Flexible`, and the stack layout widgets `Stack`, `Positioned` and `Wrap`, and the scrolling widgets `ScrollView` and `ListView` (whose items can come from a LiveView stream), and the grid widget `GridView` (a fixed number of columns, or as many columns as fit), and the adaptive widgets `Adaptive` with `AdaptiveLayout` (one layout per width class and input type) and `SafeArea` (padding clear of notches and system bars), and the content widgets `RichText` with `Span` (one paragraph with bold, italic or monospace runs), `Image` (from the app's static files or an `http(s)` URL, with a text alternative or marked decorative) and `Icon` (one of the bundled icons). `Text` takes a named `style`, a `weight`, `italic` and `align`. See the [implementation notes](docs/implementation-flow/README.md) for events, hotkeys, accessibility and test helpers.

**Examples:** a complete counter app you can run and copy is in [examples/counter](examples/counter/README.md). A multi-screen app (log in, open a note from a list, go back, with transitions, URLs, hotkeys and screen reader support) is in [examples/screens](examples/screens/README.md).


## Support (Sponsorship)

As an open-source project, subscribing will not unlock any additional features in the app. However, it would serve as
an investment in the continuous evolution and improvement of the application. So, if you'd like to contribute
financially towards the efforts, please consider these options:

* [Github Sponsorship](https://github.com/users/lyskouski/sponsorship)
* [Paypal](https://www.paypal.me/terCAD)
* [Patreon](https://www.patreon.com/terCAD)
* [Donorbox](https://donorbox.org/tercad)

Or, [buy a :coffee:](https://www.buymeacoffee.com/lyskouski).