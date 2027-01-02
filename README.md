# <img src="./phexalia-logo.svg" alt="Phexalia Framework" width="64" /> Phexalia: cross-platform framework

[![Quality Gates](https://github.com/lyskouski/elixir_liveview_native/actions/workflows/general-checks.yml/badge.svg)](https://github.com/lyskouski/elixir_liveview_native/actions/workflows/general-checks.yml)
[![Platform Checks](https://github.com/lyskouski/elixir_liveview_native/actions/workflows/platform-checks.yml/badge.svg)](https://github.com/lyskouski/elixir_liveview_native/actions/workflows/platform-checks.yml)

## About

**Phexalia** is a framework for building desktop, mobile and Web apps in [Elixir](https://elixir-lang.org/) from a single code base. You write the screens, logic and tests once, and the framework handles the differences between platforms. __Phexalia - cross-platform applications, powered by Elixir.__

- **Components** for layout, text, images, buttons, inputs and forms, in the spirit of Flutter.
- **Screens** with navigation, back history, transitions and URLs, in the spirit of Kivy.
- **Accessibility built in:** every component is made for screen readers and the keyboard, and any action can have a hotkey. The target is WCAG 2.1 level AA.
- **One library**, based on [Phoenix LiveView](https://github.com/phoenixframework/phoenix_live_view). You write no HTML, CSS or JavaScript for your screens.

A complete screen:

```elixir
defmodule MyAppWeb.HelloLive do
  use MyAppWeb, :live_view
  use LiveViewNative.UI.App, title: "Hello"

  import LiveViewNative.Component, only: [sigil_LVN: 2]
  alias LiveViewNative.UI.Event

  @impl Phoenix.LiveView
  def mount(_params, _session, socket), do: {:ok, assign(socket, name: "")}

  @impl LiveViewNative.UI.App
  def widget_tree(assigns) do
    ~LVN"""
    <Column>
      <TextField id="name" label="Your name" value={@name} on_change="rename" />
      <Text id="greeting">Hello, {if @name == "", do: "world", else: @name}!</Text>
    </Column>
    """
  end

  @impl Phoenix.LiveView
  def handle_event("rename", %Event{value: name}, socket), do: {:noreply, assign(socket, name: name)}
end
```

The project is in active development:

| Platform | Status |
|---|---|
| Web | Works today |
| Linux | Runs with `mix ui.run linux` and packages with `mix ui.package linux` |
| Windows | Runs with `mix ui.run windows` and packages with `mix ui.package windows` |
| macOS | Planned, [phase 5](#phase-5-desktop-linux-windows-macos) |
| Android, iOS | Planned, [phase 6](#phase-6-mobile-android-ios) |

Desktop and mobile apps will be offline first: Elixir runs inside the app, and a server is optional. The reasons are in the [architecture decision](docs/adr/0001-architecture.md).

**Phexalia** is built on [LiveView Native](https://github.com/liveview-native/live_view_native) and still includes its original API, which uses a separate template for each platform. New apps do not need it.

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


### Phase 5: Desktop (Linux, Windows, macOS)

The same apps, from the same sources, run in a native desktop window with menus and file dialogs. CI builds and starts the packages for Linux, Windows and macOS, and CI sends them to the Snap Store, the Microsoft Store and the Mac App Store. Flathub is prepared by CI and submitted by a person.

- [ ] **R-044** macOS packaging: `mix ui.package macos` builds a signed and notarized `.app` bundle, verified by a CI job that builds and starts it headless
- [ ] **R-097** Snap Store: `mix ui.package snap` builds a strictly confined snap that a CI job installs and starts headless, and the release pipeline uploads it with `snapcraft upload` to the channel the app chooses, using `SNAPCRAFT_STORE_CREDENTIALS`
- [ ] **R-100** Microsoft Store: `mix ui.package msix` builds an MSIX package with the app's store identity, icons, version and the Visual C++ runtime, a CI job installs and starts it, and the release pipeline publishes it with the Microsoft Store CLI (`msstore publish`), and reports clearly when an earlier version is still in review
- [ ] **R-101** Mac App Store: `mix ui.package macos --store` builds a sandboxed, signed `.pkg` with one command, as NativePHP does for iOS, taking the certificates, provisioning profile, team and App Store Connect API key from options or environment variables, checking the profile before the build, raising the build number, and offering validate-only and upload steps that the release pipeline uses, with a CI test that the app and its loopback endpoint work inside the App Sandbox
- [ ] **R-098** Offline source build for Flatpak: `mix ui.sources` lists every dependency, Elixir and Erlang/OTP with public URLs and checksums, and a CI job builds `examples/counter` from that list with the network off, as Flathub requires
- [ ] **R-099** Flatpak and Flathub: `mix ui.package flatpak` generates the whole package with one command, filling a manifest template with the app's id, version, permissions, source URLs and checksums (from R-098), creating the metainfo, `flathub.json`, `.desktop` file and icons from the app manifest, and building a `.flatpak` from source with the network off, using the app's own template `flatpak/<app-id>.yml` instead of the built-in one when it exists and changing only the marked values in it, while a CI job checks the result with `flatpak-builder-lint`, installs it and starts it headless, the release pipeline attaches the `.flatpak` and a folder with the files for Flathub, and a guide explains what the app's author does for Flathub: write that template without AI, disclose AI-generated code and open the pull request

### Phase 6: Mobile (Android, iOS)

Mobile apps are offline first: Elixir, the app's assets and its data are on the phone, and a server is optional. The first step works the way NativePHP for Mobile started, with the app running on the device and shown in a WebView, so every existing widget is available at once. The WebView is served in-process and no network port is opened, as described in [ADR 0001](docs/adr/0001-architecture.md). The second step renders the same screens with native SwiftUI and Jetpack views on the same on-device runtime.

- [ ] **R-085** Mobile runtime: a script in `native/runtime` provides the Erlang/OTP runtime for Android and iOS with pinned versions and checksums, after the ADR compares building it with reusing the runtimes of the elixir-desktop project, and records app size, supported processors and the store rules it relies on, with the Android runtime verified on Linux
- [ ] **R-091** In-app transport: page and asset requests reach the Phoenix endpoint through an in-process adapter with `server: false`, and LiveView messages go through a `Phoenix.Socket.Transport` process and a JavaScript class passed as the `LiveSocket` `transport`, tested on Linux with the real Phoenix client in Node, including request bodies, sessions, reconnects and a check that no TCP port is open
- [ ] **R-086** On-device app: `LiveViewNative.UI.Mobile` starts the app on the transport from R-091, keeps data in the app's private directory, and handles pause, resume and low-memory events from the shell so that screens continue or rejoin without losing state, tested on Linux with a mock shell
- [ ] **R-087** Android shell: a Kotlin project in `native/android` contains the runtime and the compiled app, answers the WebView's requests in `shouldInterceptRequest`, and carries request bodies and LiveView messages over `addWebMessageListener` for the app's own origin only, `mix ui.package android` builds an installable debug APK for development on Linux (the bundle for Google Play is R-104), and a script starts the unchanged `examples/counter` in an emulator with the network off
- [ ] **R-104** Android App Bundle: `mix ui.package android --store` builds a signed release `.aab` for Google Play with one command, taking the upload keystore and its passwords from options or environment variables and never writing them to the project or the output, raising the version code, containing the runtime for every supported processor with native libraries that work with 16 KB memory pages, and checking the signature and the bundle with `bundletool validate`, while a CI job builds the bundle with a throwaway key, installs the APKs that `bundletool` makes from it in an emulator and starts `examples/counter` with the network off
- [ ] **R-089** Offline guarantee: a packaged app starts and works with no network, opens no network port, loads no remote asset, keeps the bridge closed to any other page, and returns to the same screen and state after the system has stopped it, checked by tests that fail on any outside request
- [ ] **R-088** iOS shell: a Swift project in `native/ios` does the same with `WKWebView`, a `WKURLSchemeHandler` for a custom scheme and script messages, and `mix ui.package ios` builds the app for the simulator and for a device, while a CI job on a Mac builds both without a signing account, starts the unchanged `examples/counter` in the iPhone simulator with the network off and checks that the device build is complete
- [ ] **R-045** SwiftUI translator, core: layout, text, image, button and input widgets translate to SwiftUI client markup (`VStack`, `HStack`, `Text`, `Button`, `TextField`, `Toggle` and so on), verified by markup tests
- [ ] **R-046** SwiftUI translator, structure: ScreenManager, transitions, tab bars, dialogs and sheets translate to `NavigationStack`, `TabView`, `.sheet` and `.alert`, verified by markup tests
- [ ] **R-047** Jetpack translator, core: the same core widgets translate to Jetpack Compose client markup (`Column`, `Row`, `Text`, `Button`, `TextField`, `Switch` and so on), verified by markup tests
- [ ] **R-048** Jetpack translator, structure: ScreenManager, transitions, navigation bars, dialogs and bottom sheets translate to Jetpack client markup, verified by markup tests
- [ ] **R-065** Mobile accessibility: roles, names, values, states and hardware-keyboard hotkeys translate to SwiftUI accessibility modifiers and Jetpack Compose semantics, verified by markup tests, with gaps in the native clients documented
- [ ] **R-049** Platform overrides: widgets accept per-platform props and `platform={...}` blocks, always next to a default that works everywhere, with tests that each renderer picks only its own overrides and that a missing default is an error
- [ ] **R-050** Coverage matrix: a test renders every widget with every renderer, fails on undocumented gaps, and generates `docs/platform_support.md`
- [ ] **R-094** Single code base check: `mix ui.check` fails when a screen contains HTML, JavaScript, SwiftUI, Jetpack or `:wx` code, branches on a platform without a default, or uses a component or feature that a declared target does not support or declare as `:unsupported`, and it passes for every example app
- [ ] **R-051** Android native example: the counter and screens examples run with native Jetpack views, served by the runtime inside the app and with the network off, verified by a CI job that installs them in the Android emulator, uses every control, compares the state with the Web version and saves screenshots
- [ ] **R-052** iOS native example: the counter and screens examples run with native SwiftUI views, served by the runtime inside the app and with the network off, verified by a CI job that installs them in the iPhone simulator, uses every control through XCUITest, compares the state with the Web version, saves screenshots and also builds them for a device
- [ ] **R-066** Screen reader check: CI jobs use the gallery and screens examples from start to finish by keyboard with the real NVDA, VoiceOver on macOS and Orca through Guidepup and compare what is spoken with the expected role, name, value and state, check Android with TalkBack where the emulator has it and otherwise with the Accessibility Test Framework, check iOS with `performAccessibilityAudit` and the accessibility tree because the simulator has no VoiceOver, fix the problems found or add them to the roadmap, and write in `docs/platform_support.md` which results come from automation only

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
- [ ] **R-083** Platform CI, Android: the workflow runs the Gradle unit tests, builds the example app as an `.aab` (R-104), installs it through `bundletool` and runs the shared scenarios in an Android emulator on a Linux runner with the network off, covering notifications, on-device SQLite, vibration requests, and successful and failed fingerprint checks simulated by the emulator
- [ ] **R-084** Platform CI, iOS: the workflow builds the Swift package and the example app on a `macos` runner and runs the shared scenarios through XCUITest in the iOS simulator with the network off, covering notifications, on-device SQLite, haptic requests, and successful and failed Face ID checks simulated by the simulator, without code signing

### Phase 8: Developer experience and release

A developer can generate a new cross-platform app and its screens from Mix tasks, follow the guides and install a published release.

- [ ] **R-053** Project generator: `mix ui.new my_app` creates one project with one screen that runs on the Web, desktop and mobile from the same sources, and passing tests, verified by a test that generates and compiles a project
- [ ] **R-054** Screen generator: `mix ui.gen.screen Settings` adds a screen module, registers it in the ScreenManager and adds a test, verified by generator tests
- [ ] **R-055** Hot reload on desktop: the hot reload from R-095, with the same state kept, works in the open desktop window on Linux, Windows and macOS, tested through the mock window backend
- [ ] **R-096** Hot reload on mobile: a debug build on an emulator, a simulator or a phone on the same network connects to the developer's computer with a one-time code and gets the hot reload from R-095, while release builds contain no such connection, tested with the mock shell and in the Android emulator
- [ ] **R-105** Cleanup, generators: the original LiveView Native Mix tasks (`lvn.*`), their code generation, templates and tests are removed, together with the dependencies only they use, after every command a Phexalia app needs exists as a `mix ui` task, and all examples and a project generated by `mix ui.new` still build and pass their tests
- [ ] **R-106** Cleanup, original API: everything that no Phexalia app, renderer, platform shell or `mix ui` task uses is removed (modules, separate templates per platform, test helpers, assets, configuration and dependencies), while the parts still in use, such as the `~LVN` template parser, stay, with an ADR that lists what was kept and why and replaces the earlier decision to keep the original API, a changelog entry that names each removed public module, the DockYard copyright notice kept in `LICENSE.md`, all platform checks green, and a test that fails when a module in `lib/` is not reachable from the framework's public API or its Mix tasks
- [ ] **R-056** Guides: `guides/` teaches the framework to someone who knows Elixir but not this project, in the layout Phoenix LiveView uses, with a welcome page that explains the idea, builds a first screen and links every other guide, sections for building an app (components, layout, events, forms, screens and navigation, theming, actions and hotkeys, accessibility, data and offline use, device features, testing), for each platform (setup, packaging, stores) and for deployment and security, and cheatsheets for components and `mix ui` tasks, with every code example compiled or run by the test suite
- [ ] **R-103** Documentation site: `mix docs` builds a site like [Phoenix LiveView's](https://phoenix-live-view.hexdocs.pm/welcome.html) that opens on the welcome guide, with guides and modules in named groups, a page with an example, props, events and accessibility notes for every component, documentation for every public module, function and callback and for the JavaScript hooks, links to the source, search and `llms.txt`, without internal notes such as ADRs, built by a CI job that fails on any warning or broken link, and published to HexDocs together with the release (R-058)
- [ ] **R-057** README update: the README describes the new framework and links the guides
- [ ] **R-058** Hex release: one script in `ci/release` checks the version, the changelog, the docs and that the package name on Hex is free or owned by this project, and publishes the package, the generator archive and the docs with `mix hex.publish --yes` through Hex Workload Identity, without a stored key, when a version tag is pushed, while every pull request runs the same script as a dry run
<!-- factory:roadmap:end -->

### Roadmap assumptions

These assumptions were made by the automated roadmap stage without human input:

- The package keeps the `live_view_native` name and its current API, so existing tests keep passing, until R-105 and R-106 remove what the framework does not use. New framework code goes under `LiveViewNative.UI`, and a rename is left for a person to decide.
- The Web is the first platform because it can be fully tested with `mix test` on Linux.
- Desktop uses a local Phoenix endpoint shown in an OTP `:wx` WebView window, so it reuses the HTML renderer. Fully native wxWidgets controls are out of scope.
- Installed apps are offline first. On mobile, as on desktop, Elixir runs inside the app and a server is optional. Mobile starts with the HTML renderer in a WebView that is served in-process, with no network port, and native SwiftUI and Jetpack rendering follows on the same on-device runtime.

## Getting started

Apps run on the Web today. You need Elixir 1.15 or newer.

### Try an example

```
$ git clone https://github.com/lyskouski/elixir_liveview_native.git
$ cd elixir_liveview_native/examples/counter
$ mix deps.get
$ mix phx.server
```

Open [localhost:4000](http://localhost:4000). There are three examples to run and copy from:

- [examples/counter](examples/counter/README.md): one screen with two buttons and hotkeys.
- [examples/screens](examples/screens/README.md): log in, open a note from a list and go back, with transitions and URLs.
- [examples/gallery](examples/gallery/README.md): every core widget on its own screen, at `/gallery/<name>`.

To start your own app, follow the steps below. You add one library to a [Phoenix](https://hexdocs.pm/phoenix/up_and_running.html) app, and no other LiveView Native packages.

### 1. Create a Phoenix app

Phexalia currently works with Phoenix 1.7 and LiveView 1.0. Skip this step if you already have such an app.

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

### 3. Add the styles and browser hooks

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

Register the browser hooks in `assets/js/app.js`. They handle hotkeys, move the focus when screens switch, add arrow key navigation to tabs and focus handling to the drawer, keep the focus when an `AnimatedSwitcher` replaces its child, recognize tap, double tap, long press and swipes on a `GestureDetector`, and report the window size so that a layout can adapt. Add the import, and add `hooks` to the existing `LiveSocket` options:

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

### Run and package

An app declares its name, identifier, icon, start screen and permissions once, in a `ui:` block of `project/0` in `mix.exs`. The version is the `mix.exs` `:version`. This is the block of `examples/counter`:

```elixir
ui: [
  name: "Counter",
  id: "dev.phexalia.counter",
  icon: "assets/icon.svg",
  start: "/",
  router: CounterWeb.Router,
  permissions: []
]
```

The `icon` is a square SVG file. Each permission is written as `camera: "reason shown to the user"`. Then one command runs the app and one packages it, with the platform as an argument:

```
$ mix ui.run                       # the same as mix ui.run web
$ mix ui.run web                   # starts the server and prints the URL of the start screen
$ mix ui.run linux                 # opens the app in a desktop window on Linux
$ MIX_ENV=prod mix ui.package web  # builds a release in _build/prod/rel/<app>
$ MIX_ENV=prod mix ui.package linux  # writes _build/prod/ui/linux/<app>-<version>-linux-<arch>.tar.gz
$ mix ui.run windows               # opens the app in a WebView2 window on Windows
$ MIX_ENV=prod mix ui.package windows  # writes _build/prod/ui/windows/<app>-<version>-windows-<arch>.zip
```

The page title comes from `name`. `web`, `linux` and `windows` run and package. `mix ui.run linux` opens one window titled with `name`, serves the app on a random loopback port behind a per-launch token, and exits when the window is closed. It needs a display, Erlang/OTP with `wx` (`erlang-wx`) and WebKitGTK. `mix ui.package linux` writes a self-contained tarball with ERTS, the release, a `bin/<app>-desktop` launcher, a `.desktop` menu entry and the icon. The user's machine needs no Erlang, Elixir or Mix, only GTK 3, WebKitGTK and the wxGTK libraries. `mix ui.run windows` opens the same window on Windows, always with WebView2 (Microsoft Edge), never the IE engine. `mix ui.package windows` writes a self-contained zip with ERTS, the release, a `bin\<app>-desktop.cmd` launcher and the icon. The user's machine needs no Erlang, Elixir or Mix, only Windows 10 or 11, the WebView2 Runtime and the Visual C++ 2015-2022 runtime. `macos`, `android` and `ios` stop with a message that names the roadmap item that adds them. See the implementation notes for [R-092](docs/implementation-flow/R-092.md), [R-041](docs/implementation-flow/R-041.md), [R-042](docs/implementation-flow/R-042.md) and [R-043](docs/implementation-flow/R-043.md), and [docs/platform_support.md](docs/platform_support.md) for what is proved on each system.

In `MIX_ENV=dev`, `mix ui.run web` has hot reload; desktop targets do not. Save a file and every open page shows the change in about a second, on the same screen and with the same values. A compile error keeps the app running on the old code and is shown in a panel over the screen; its "Hide" button has the hotkey `Escape`. A change to a screen host's `:screens`, `:widgets`, `:transition` or `:path`, or to a screen's options, restarts the app and sends every page to the start screen. A change to `mix.exs` or `config/` needs a new `mix ui.run`. In the terminal, `r` reloads, `R` restarts with fresh state, `h` lists the keys and `q` quits. These are terminal keys, not hotkeys of the app. Under `iex -S mix ui.run`, call `LiveViewNative.UI.HotReload.reload/0` and `restart/0` instead. `mix ui.run --no-hot-reload` turns it off. Apps need no code or config for it, and a release never contains it. See [the implementation notes](docs/implementation-flow/R-095.md).

### Components

| Group | Components |
|---|---|
| Layout | `Column`, `Row`, `Container`, `Padding`, `Center`, `Align`, `SizedBox`, `Spacer`, `Expanded`, `Flexible`, `Stack`, `Positioned`, `Wrap` |
| Lists and grids | `ScrollView`, `ListView`, `GridView` |
| Phone, tablet and desktop sizes | `Adaptive` with `AdaptiveLayout`, `SafeArea` |
| Text and media | `Text`, `RichText` with `Span`, `Image`, `Icon` |
| Buttons | `Button`, `ElevatedButton`, `TextButton`, `OutlinedButton`, `IconButton`, `FloatingActionButton` |
| Inputs | `TextField`, `Checkbox`, `Switch`, `Radio`, `Slider`, `Dropdown` with `DropdownItem`, `DatePicker` |
| Forms | `Form`, which shows field errors and blocks submitting while they remain |
| App structure | `Scaffold`, `AppBar`, `TabBar` with `Tab`, `BottomNavigationBar` and `Drawer` with `NavigationItem`, which switch screens of a `ScreenManager` |
| Overlays | `Dialog` with `DialogAction`, `BottomSheet`, `Snackbar`, `Tooltip` |
| Display | `Card`, `ListTile`, `Divider`, `Chip`, `Badge`, `Avatar`, `LinearProgress`, `CircularProgress` |
| Animations | `AnimatedContainer`, `AnimatedOpacity`, `AnimatedSwitcher` |
| Gestures | `GestureDetector`, with tap, double tap, long press and swipes, and a visible button for every gesture other than tap |

To see every component in use, run the [gallery example](examples/gallery): one screen per component at `/gallery/<name>`, for example `/gallery/slider`, written once with no platform code.

An app can also [build its own widgets from these](docs/implementation-flow/R-036.md): a composite widget declares validated props and events with `WidgetDef` and is expanded into the components above on every platform.

### Next steps

- [Events](docs/implementation-flow/R-009.md): react to presses, typing and selections.
- [Several screens](docs/implementation-flow/R-014.md), their [URLs](docs/implementation-flow/R-017.md) and [transitions](docs/implementation-flow/R-016.md).
- [Hotkeys](docs/implementation-flow/R-061.md), [desktop menu hotkeys](docs/implementation-flow/R-064.md) and [accessibility checks](docs/implementation-flow/R-062.md).
- [Accessibility](docs/accessibility.md): which WCAG 2.1 AA criteria the framework meets and which ones your app must meet.
- [Tests](docs/implementation-flow/R-010.md): find, tap and fill in components by their id.
- [All implementation notes](docs/implementation-flow/README.md).

## Support (Sponsorship)

As an open-source project, subscribing will not unlock any additional features in the app. However, it would serve as
an investment in the continuous evolution and improvement of the application. So, if you'd like to contribute
financially towards the efforts, please consider these options:

* [Github Sponsorship](https://github.com/users/lyskouski/sponsorship)
* [Paypal](https://www.paypal.me/terCAD)
* [Patreon](https://www.patreon.com/terCAD)
* [Donorbox](https://donorbox.org/tercad)

Or, [buy a :coffee:](https://www.buymeacoffee.com/lyskouski).
