# ADR 0001: Architecture

Status: Accepted

Date: 2026-12-28

Revised: 2026-12-29. Mobile is now offline first: Elixir runs on the device. The first version of this record had mobile apps connect to an Elixir server. The mobile WebView is served in-process, without a local web server, after a comparison with other WebView frameworks. The goal now requires a single code base for all platforms, see "One code base".

Roadmap item: R-001. The pipeline's working record for this decision is `docs/adr/R-001.md`.

## Context

### Goal

The goal is stated in `docs/ABOUT.md`, which takes priority over `README.md`:

> The goal of the solution is to create framework on Elixir that will be similar to Kivy framework regarding the screen manipulation and powerful as Flutter (variations of components). That will help to create an application for desktop (Windows, Linux, macOS), mobile (iOS, Android), and Web.
>
> An application is written once. Desktop, mobile and Web are built from a single code base: the screens, components, application logic and tests are the same sources for every platform. The framework handles the differences between platforms. An application needs platform-specific code only when it chooses to use or adjust a feature of one platform.

### What the repository is today

- `mix.exs` declares the `:live_view_native` application at version `0.4.0-rc.1`, requires Elixir `~> 1.15` and depends on `phoenix_live_view ~> 1.0.18`.
- It is a LiveView Native **server library**. It compiles `.neex` template files and `~LVN` sigil templates into markup for format plugins such as `:swiftui` and `:jetpack`. The plugins and the native clients that display the markup live in other repositories.
- `~LVN` is the macro `LiveViewNative.Component.sigil_LVN/2` in `lib/live_view_native/component.ex`. It compiles the template at build time with `EEx` using `LiveViewNative.TagEngine` as the engine and `LiveViewNative.Template.Engine` as the tag handler. The result is a `Phoenix.LiveView.Rendered` struct, the same as HEEx. The sigil does **not** go through `LiveViewNative.Template.Parser`.
- `LiveViewNative.Template.Parser` turns a markup **string** into a Floki-compatible tuple tree `{tag, attrs, children}` (`parse_document/2`, `parse_document!/2`). Today its only caller in `lib/` is the test client's `ViewTree`.
- The repository has no widget model, no screen manager and no HTML renderer of its own.

### Forces

1. The existing public API and test suite must keep working, because the package has users.
2. Most of the work must be testable with `mix test` on Linux CI, without simulators or a display.
3. Six targets must be covered by a small team. Writing a full renderer per platform from scratch is not affordable.
4. Later roadmap items (R-002 onward) need fixed names and paths so they do not reopen these questions.
5. Installed apps (desktop and mobile) must start and work without a network connection.
6. An app must be written once and built for every platform from the same sources.

## Decision

Build the new framework on top of LiveView Native. Use one HTML renderer for the Web and for desktop (shown in an OTP `:wx` WebView window). Put all new code under the `LiveViewNative.UI` namespace.

**Installed apps are offline first.** On desktop and on mobile, the Elixir app, its assets and its data are on the device. The app starts and works with no network. A server is optional and is used only for what needs one, such as syncing data between devices. The Web is the exception: a browser cannot run Elixir, so a Web app keeps its connection to a server.

Mobile gets there in two steps:

1. **WebView first, in the way NativePHP for Mobile started.** The iOS or Android app is a thin shell that contains the Erlang/OTP runtime and the compiled Elixir app. It shows the app in the system WebView (`WKWebView` on iOS, `android.webkit.WebView` on Android) and answers the WebView's requests in-process, without opening a network port (see "How the mobile WebView is served"). It uses the same HTML renderer, widgets and tests as the Web and desktop. Device features go through a native bridge (R-068, R-069).
2. **Native rendering second.** The widget tree is translated to SwiftUI and Jetpack markup for the existing clients, which talk to the Elixir app on the device instead of a remote server. An app can move to native rendering without changing its screens.

**Every app has one code base.** One Mix project with one set of screens is built for all six platforms (see "One code base").

Rejected or deferred alternatives, in short:

- Native wxWidgets controls for desktop: deferred. It would be a third full renderer and could only be tested under a display. It can be added later as another `LiveViewNative.UI.Renderer` implementation.
- Mobile clients that connect to a remote Elixir server: rejected as the default, because the app is unusable without a connection. This was the first version of this decision.
- Native SwiftUI and Jetpack rendering as the first mobile step: deferred to step 2. It needs a second and third renderer before any app runs on a phone.
- A Phoenix web server on a loopback port inside the mobile app: rejected for step 1. It is the simplest option and the elixir-desktop project uses it, but iOS can take the listening socket away while the app is suspended, other apps on the phone can reach the port, and it needs a token to stay safe.
- A separate template or render module per platform, as LiveView Native does with `render_component` and a `format`: rejected for `LiveViewNative.UI` apps, because every screen would be written several times. It stays available to existing LiveView Native users.
- A separate new framework and package: rejected. It throws away working, tested code and breaks current users.

### One code base

| Part of an app | Written once | May differ per platform |
|---|---|---|
| Screens, components, events and navigation | Yes. Screens are `LiveViewNative.UI` widget trees and contain no HTML, SwiftUI, Jetpack or `:wx` code | Optional overrides, always with a default that works everywhere (R-049) |
| Layout | Yes. Adaptive widgets react to the available space and input type, not to the platform's name (R-093) | Safe areas and window controls, handled by the framework |
| Application logic and data access | Yes. The storage API is the same wherever the data is kept (R-073, R-076) | Where the data is kept |
| Device features | One Elixir API per feature (R-067) | The implementation, in the framework or in an extension |
| App name, identifier, version, icon and permissions | Declared once in the project (R-092) | Signing and store settings |
| Tests and UI scenarios | Yes. The same scenarios run on each platform (R-081 to R-084) | The driver that runs them |

Rules:

- A screen that uses no override must work on every platform. A feature that a platform lacks reports `:unsupported`, and the screen still works.
- Platform code belongs in the framework, in its shells under native/, or in an extension that implements a `LiveViewNative.UI.Native` contract. It never belongs in a screen.
- An app must not assume where Elixir runs. On desktop and mobile there is one user and Elixir is on the device. On the Web, one server runs the app for many users at once, so data and processes are always scoped to a user or a session, and a storage call can be answered later by the browser.
- `mix ui.check` (R-094) finds violations of these rules.

### How the mobile WebView is served

Other frameworks that show an app in a WebView without an external server:

| Framework | How the page reaches the WebView | Local web server |
|---|---|---|
| NativePHP for Mobile, WebView mode | The shell intercepts each request (`shouldInterceptRequest` on Android, `WKURLSchemeHandler` on iOS) and passes it to PHP in the same process | No |
| .NET Blazor Hybrid | Components run in the native process and send UI changes to the WebView through a local message channel | No |
| Tauri | A custom protocol answered by the app. A localhost plugin exists, with a warning about its security risks | No by default |
| Capacitor | Bundled files through a custom scheme on iOS and an intercepted `https://localhost` on Android. The app logic is JavaScript in the page | No |
| NativePHP for Desktop | PHP's built-in web server on the device, shown in Electron | Yes |
| elixir-desktop | A Phoenix endpoint on a loopback port, on desktop and mobile | Yes |

A server-driven UI needs both parts: NativePHP's request interception for pages and assets, and Blazor Hybrid's message channel for live updates. LiveView supports both without changes to Phoenix:

1. **Pages and assets.** The shell passes the intercepted request to Elixir, which calls the app's Phoenix endpoint as a plug, through an adapter that returns the response to the shell. The endpoint runs with `server: false`, so nothing listens.
2. **Live updates.** A WebView cannot intercept WebSockets, so the page does not use one. `LiveSocket` takes a `transport` option. The page passes a class with the WebSocket interface that sends its messages over the native bridge. In Elixir, a process per page drives `Phoenix.LiveView.Socket` through the callbacks of `Phoenix.Socket.Transport`.

Checked on 2026-12-29 with a prototype on Linux (Phoenix 1.7.26, LiveView 1.0.22): the unmodified Phoenix JavaScript client in Node, with such a transport, loaded the counter page, joined the LiveView, sent the button event and received the update, while the Elixir VM had no open TCP socket. It has not been checked inside a WebView yet (R-087, R-088).

Rules for the shells:

- **Origin.** Android uses an `https://` origin that is reserved for apps, `https://appassets.androidplatform.net` by default. iOS uses a custom scheme, because `WKURLSchemeHandler` cannot take over `http` or `https`.
- **Request bodies.** Android does not give the body of an intercepted request to the shell. The page sends it over the bridge with an id, and the shell waits for that body before it calls Elixir. NativePHP had a bug where the request overtook its body. Live events are not affected, because they use the message channel.
- **Sessions.** The session belongs to the Elixir side of the app and does not depend on the WebView's cookie storage.
- **Bridge access.** Only the app's own pages can use the bridge, and the full origin is compared, never a part of it. Android uses `addWebMessageListener` with an allowed origin, not `addJavascriptInterface`. Links to other sites open in the system browser.
- **Browser features.** WebKit does not treat a custom scheme as secure, so service workers and some other browser features are missing on iOS. Notifications, biometrics and storage use the native bridge on mobile, never the browser versions.
- **Development.** Debug builds may load the app from a Phoenix server on the developer's computer for live reload. Release builds must not.

Desktop keeps the loopback port with a per-launch token (R-038). Erlang's `:wxWebView` can load a URL, set a page and run a script, but it has no request or message handlers. If that changes, desktop should move to the same in-process design.

Sources: [NativePHP request body bug](https://github.com/NativePHP/mobile-air/issues/810), [Blazor Hybrid](https://learn.microsoft.com/en-us/aspnet/core/blazor/hybrid), [Tauri localhost plugin](https://docs.rs/crate/tauri-plugin-localhost/2.2.0), [Android native bridges](https://developer.android.com/develop/ui/views/layout/webapps/native-api-access-jsbridge), [WebViewAssetLoader](https://developer.android.com/reference/androidx/webkit/WebViewAssetLoader), [Apple on loopback sockets](https://lists.apple.com/archives/macnetworkprog/2011/Aug/msg00008.html).

### What is kept from LiveView Native

Nothing listed here is renamed or removed.

| Component | Module(s) and file(s) | How the new framework uses it |
|---|---|---|
| Template parser | `LiveViewNative.Template.Parser` (`lib/live_view_native/template/parser.ex`), `LiveViewNative.Template.Parser.Guards` (`lib/live_view_native/template/parser/guards.ex`), `LiveViewNative.Template.ParseError` (`lib/live_view_native/template/parse_error.ex`) | R-004 renders a `~LVN` template to markup, then calls `parse_document/2` on that **rendered markup** and maps the `{tag, attrs, children}` tuples to a `LiveViewNative.UI.Widget` tree. |
| `~LVN` sigil and template compilers | `LiveViewNative.Component.sigil_LVN/2` (`lib/live_view_native/component.ex`), `LiveViewNative.Engine` (`lib/live_view_native/engine.ex`) for `.neex` files, `LiveViewNative.Template.Engine` (`lib/live_view_native/template/engine.ex`) | Stays the way developers write screens. `~LVN` compiles through `LiveViewNative.TagEngine` and `LiveViewNative.Template.Engine`, unchanged. |
| Tag engine | `LiveViewNative.TagEngine` (`lib/live_view_native/tag_engine.ex`), `LiveViewNative.Renderer` (`lib/live_view_native/renderer.ex`), `LiveViewNative.Template.Safe` (`lib/live_view_native/template/safe.ex`) | Compiles templates, dispatches `render/2` by interface and escapes values. Unchanged. |
| Plugin and format registry | `use LiveViewNative`, `LiveViewNative.plugins/0`, `LiveViewNative.fetch_plugin/1`, `LiveViewNative.fetch_plugin!/1`, `LiveViewNative.available_formats/0` (`lib/live_view_native.ex`), `LiveViewNative.PluginError` (`lib/live_view_native/plugin_error.ex`) | The mobile translators deliver their output through the existing `:swiftui` and `:jetpack` formats. |
| Content negotiation | `LiveViewNative.ContentNegotiator` (`lib/live_view_native/content_negotiator.ex`), `LiveViewNative.LiveView` (`lib/live_view_native/live_view.ex`) | Chooses HTML or native output for each connection. |
| LiveView transport | `Phoenix.LiveView` (`phoenix_live_view ~> 1.0.18`) over the LiveView socket, `LiveViewNative.LVN` client commands (`lib/live_view_native/lvn.ex`), `LiveViewNative.LiveReloader` (`lib/live_view_native/live_reloader.ex`) | The single transport for every platform. On desktop and mobile both ends are on the device. In mobile step 1 the messages go over the native bridge instead of a WebSocket. |
| Test client | `LiveViewNativeTest` (`lib/live_view_native_test.ex`) and the modules in `lib/live_view_native/test/` (`ClientProxy`, `ViewTree`, `UploadClient`, and the structs in `lib/live_view_native/test/structs.ex`) | Tests native-format output. `LiveViewNative.UI.Test` (R-010) is built on top of it. |
| Mix tasks | `lib/mix/tasks/lvn*.ex` (`mix lvn`, `lvn.gen`, `lvn.gen.layout`, `lvn.gen.live`, `lvn.setup`, `lvn.setup.config`, `lvn.setup.gen`) | Stay as they are. New tasks use the `ui.*` prefix: `mix ui.package` (R-042), `mix ui.new` (R-053), `mix ui.gen.screen` (R-054). |

### How each platform renders

| Platform | Renderer | Transport | What the user sees | How it is tested on Linux CI |
|---|---|---|---|---|
| Web | HTML renderer (the HTML implementation of `LiveViewNative.UI.Renderer`) | Phoenix LiveView socket | A page in the browser | `Phoenix.LiveViewTest` |
| Linux | The same HTML renderer | The app's Phoenix endpoint on a loopback port with a per-launch token, shown in an OTP `:wx` window with `:wxWebView` (WebKitGTK backend) | A native window with web content | Smoke test under `xvfb-run` (R-041); mock window backend otherwise (R-039) |
| Windows | The same HTML renderer (WebView2 backend) | Same as Linux | A native window with web content | Mock window backend only. A person checks the real app (R-043) |
| macOS | The same HTML renderer (WKWebView backend) | Same as Linux | A native window with web content | Mock window backend only. A person checks the real app (R-044) |
| iOS, step 1 | The same HTML renderer (`WKWebView`) | In-process: requests through a custom URL scheme, live updates over the native bridge. No network port | An installed app with web content, working offline | Transport and runtime tests with a mock shell (R-091, R-086). A person checks the real app (R-088) |
| Android, step 1 | The same HTML renderer (`android.webkit.WebView`) | In-process: intercepted requests, live updates over the native bridge. No network port | An installed app with web content, working offline | Transport and runtime tests with a mock shell (R-091, R-086) and an emulator run with the network off (R-087) |
| iOS, step 2 | SwiftUI translator: widget tree to markup for the existing SwiftUI client | Existing `:swiftui` format from the Elixir app on the device | Native SwiftUI views through the existing LiveView Native SwiftUI client | Markup tests (R-045, R-046). A person checks device runs (R-052) |
| Android, step 2 | Jetpack translator: widget tree to markup for the existing Jetpack client | Existing `:jetpack` format from the Elixir app on the device | Native Jetpack Compose views through the existing LiveView Native Jetpack client | Markup tests (R-047, R-048). A person checks device runs (R-051) |

Shared pipeline for every platform:

```mermaid
flowchart LR
    T["~LVN template"] -->|render| M[markup]
    M -->|LiveViewNative.Template.Parser| W[LiveViewNative.UI.Widget tree]
    W -->|LiveViewNative.UI.Diff| O[diff ops]
    O -->|LiveViewNative.UI.Renderer| H["HTML (Web, desktop WebView, mobile WebView)"]
    O -->|LiveViewNative.UI.Renderer| S["SwiftUI markup (iOS, step 2)"]
    O -->|LiveViewNative.UI.Renderer| J["Jetpack markup (Android, step 2)"]
```

### Namespace

- All new framework code goes under the `LiveViewNative.UI` namespace, in the directory lib/live_view_native/ui/ (created by R-002). Its tests go under test/live_view_native/ui/.
- Modules already planned in the roadmap: `LiveViewNative.UI.Widget`, `LiveViewNative.UI.WidgetDef`, `LiveViewNative.UI.Diff`, `LiveViewNative.UI.Renderer`, `LiveViewNative.UI.App`, `LiveViewNative.UI.Screen`, `LiveViewNative.UI.ScreenManager`, `LiveViewNative.UI.Test`, `LiveViewNative.UI.Desktop` and `LiveViewNative.UI.Mobile`. Their own tickets may refine these names.
- Existing public modules are not renamed or removed. The existing test suite must keep passing unchanged.

## Consequences

**Positive**

- An app is written, tested and fixed once for all six platforms.
- Installed apps are offline first: they start and work without a network, answer without a round trip to a server, and keep their data on the device.
- The Web, desktop and the first mobile step share one renderer, one theme and one set of snapshot tests. Every widget that works on the Web can run on a phone before any native renderer exists.
- In mobile step 1 no port is open, so no other app can connect, no token is needed, and there is no listening socket for iOS to take away.
- SQLite and Mnesia can run inside the mobile app, because Elixir does (R-075, R-076).
- Native mobile rendering can reuse the SwiftUI and Jetpack clients that already exist, so for step 2 this repository only has to produce markup.
- Most of the stack (widget tree, diff, HTML renderer, screen manager, mobile translators) can be tested with `mix test` on Linux, with no display.
- Current LiveView Native users see no API change.
- Later tickets can cite this record instead of deciding these questions again.

**Negative**

- A component can only offer what every platform can do or replace with a fallback. Features of one platform need an override or an extension.
- App code has to work both for one user on a device and for many users on a server. This rules out shortcuts such as global state in a single process.
- Desktop UI is web-rendered inside a WebView, not built from native wx controls. Look, feel and the accessibility tree come from the WebView.
- Until step 2, the same is true of mobile: a WebView app can feel less native than SwiftUI or Jetpack views.
- Desktop runs a local HTTP endpoint. Its safety depends on binding to loopback and on the per-launch token (R-038).
- Mobile needs its own request adapter and LiveView transport, which this project has to maintain and test against new Phoenix and LiveView versions (R-091). Desktop and mobile are served in different ways.
- Each mobile app contains the Erlang/OTP runtime. This makes the download larger, and the runtime has to be built or obtained for iOS and Android and kept on the same OTP version as the app (R-085).
- iOS and Android suspend apps in the background, and Elixir stops with them. The app must save its state and continue or rejoin the LiveView when it returns (R-086, R-089). Work that must happen while the app is closed has to use the system's own scheduling (R-072).
- Data created offline on several devices can conflict. Apps that use a server need a sync rule (R-090).
- Code and secrets shipped in the app can be extracted by its user. Anything that must stay secret or be enforced belongs on a server.
- Templates are rendered to markup and then parsed again to build the widget tree (R-004). This costs time on each update, and the widget tree exists next to LiveView's own `Rendered` diffing. R-004 and R-005 must measure this cost.
- Limits of the SwiftUI and Jetpack clients become limits of native rendering on mobile, and their releases are outside this repository's control.
- The `live_view_native` package name stays for now, although it no longer describes the product.
- The test `test/docs/adr_0001_test.exs` checks that every backticked path under lib/ quoted in this record exists, so moving a quoted file requires editing this record.

## Assumptions

Carried over from the "Roadmap assumptions" section of `README.md`:

- The package keeps the `live_view_native` name and its current API, so existing tests keep passing. New framework code goes under `LiveViewNative.UI`, and a rename is left for a person to decide.
- The Web is the first platform because it can be fully tested with `mix test` on Linux.
- Desktop uses a local Phoenix endpoint shown in an OTP `:wx` WebView window, so it reuses the HTML renderer. Fully native wxWidgets controls are out of scope.
- Installed apps are offline first. On mobile, as on desktop, Elixir runs inside the app and a server is optional. Mobile starts with the HTML renderer in a WebView that is served in-process, with no network port, and native SwiftUI and Jetpack rendering follows on the same on-device runtime.

Added by this record:

- Keeping the package name is a temporary decision, and a person should revisit it (see R-057 and R-058).
- Not verified: that `:wxWebView` is available in the OTP builds used by CI and by end users. It depends on how wxWidgets was built. R-039 must skip cleanly when it is missing.
- Not verified: that the current SwiftUI and Jetpack clients support every element the translators will need. R-045 to R-048 own this.
- Not verified: how the existing SwiftUI and Jetpack clients connect inside the app. They expect a URL, so step 2 needs either a client that accepts the in-process transport or a loopback port with a per-launch token that is opened again after each resume. The first ticket of step 2 (R-045) must decide this.
- Not verified: that an app with an embedded Erlang/OTP runtime passes App Store and Google Play review for this project. R-085 must record the store rules it relies on. No code may be downloaded and run after installation.
- The planned directory lib/live_view_native/ui/ is written without backticks here because it does not exist yet, and the guard test checks every backticked path under lib/.
