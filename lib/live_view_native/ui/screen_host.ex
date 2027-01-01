defmodule LiveViewNative.UI.ScreenHost do
  @moduledoc """
  Keeps one `LiveViewNative.UI.ScreenManager` in a LiveView, renders only
  the current screen and routes widget events to it. See
  `docs/adr/R-014.md`.

  ## Usage

      defmodule MyAppWeb.ScreensLive do
        use Phoenix.LiveView
        use LiveViewNative.UI.ScreenHost,
          screens: [MyApp.Screens.Home, MyApp.Screens.Details]
      end

      defmodule MyApp.Screens.Home do
        use LiveViewNative.UI.Screen, name: :home, title: "Home"

        alias LiveViewNative.UI.Widget

        @impl LiveViewNative.UI.Screen
        def render(_assigns) do
          Widget.new("Column", [], [
            Widget.new("Text", [id: "home-title"], ["Home"]),
            Widget.new("Button", id: "open", label: "Open details", events: [on_press: "open"])
          ])
        end

        @impl LiveViewNative.UI.Screen
        def handle_event("open", _event, screen), do: {:push, :details, screen}
      end

  The LiveView needs no `mount/3`, `render/1` or `widget_tree/1`.

  ## Options

  Options are checked at compile time. Anything wrong raises
  `ArgumentError` with a message that names the problem.

    * `:screens` (required) - a non-empty literal list of modules that
      `use LiveViewNative.UI.Screen`, with unique screen names. The first
      one is the screen shown on mount.
    * `:widgets` - passed to `use LiveViewNative.UI.App` unchanged.
    * `:transition` - the default transition of every push and switch
      (see "Transitions"). A literal struct such as
      `%LiveViewNative.UI.Transition.FadeTransition{duration: 250}` or a
      `new/1` call with literal options such as
      `LiveViewNative.UI.Transition.SlideTransition.new(direction: :up)`,
      on one of `NoTransition`, `FadeTransition`, `SlideTransition` and
      `SwapTransition`. Defaults to `NoTransition`, which renders no
      transition at all. Any other value, such as `:fade` or a variable,
      fails to compile.
    * `:path` - the base URL path of the host, a literal string such as
      `"/app"`. It gives every screen its own URL (see "Routing"). It must
      start with `/`, must not end with `/` unless it is just `"/"`, and
      may contain only non-empty segments of `A-Z a-z 0-9 _ - . ~`. With
      it, every screen name must be a URL segment matching
      `~r/\\A[a-z][a-z0-9_]*\\z/`. Without it, the host keeps one URL for
      every screen.

  There is no `:title` option: the page title is the current screen's
  title.

  ## How it works

  `use LiveViewNative.UI.ScreenHost` calls `use LiveViewNative.UI.App`,
  so rendering, event decoding, hotkeys, `LiveViewNative.UI.HTMLRenderer`
  and `LiveViewNative.UI.Test` work as for any App. On top of that it:

    * builds every screen with `LiveViewNative.UI.Screen.new/2` on mount
      and adds them, in list order, to one manager. The first screen gets
      `on_pre_enter/1` and `on_enter/1`. The manager is kept in the single
      assign `:lvn_screen_manager`; read it with `manager/1` and
      `current_screen/1`.
    * defines `widget_tree/1`, which returns only the current screen's
      `render/1` result. Other screens are not rendered and are not in the
      DOM. A LiveView that defines `widget_tree/1` itself fails to compile.
    * defines a `handle_event/3` clause for `%LiveViewNative.UI.Event{}`.
      Every widget event that `LiveViewNative.UI.App` accepts goes to the
      current screen's `handle_event/3`, and the returned screen is stored
      back in the manager. If the LiveView defines its own
      `handle_event/3`, it still receives every other event (its own
      `phx-*` elements); a clause of it that matches
      `%LiveViewNative.UI.Event{}` is never reached. `handle_info/2` is
      untouched, except for the framework's own `{:lvn_service, ...}` and
      `{:lvn_run_commands, ...}` messages, which a hook handles first.
    * runs the commands screens queue with
      `LiveViewNative.UI.Screen.command/2` after each mount, event, URL
      change and navigation helper, and delivers each result to the
      screen that queued it while that screen is on the active chain
      (`docs/adr/R-040.md`).

  A widget event for a widget that is not on the current screen is
  rejected by `LiveViewNative.UI.App` with `:unknown_widget`, so a forged
  event cannot reach a screen that is not shown.

  ## Navigation

  A screen asks for navigation by returning `{:push, name, screen}`,
  `{:switch_to, name, screen}` or `{:pop, screen}` from its
  `handle_event/3` (see `LiveViewNative.UI.Screen`). LiveView code, for
  example in `handle_info/2`, uses `push_screen/3`, `switch_screen/3` and
  `pop_screen/2`, which `use LiveViewNative.UI.ScreenHost` imports.

  To hand data to the screen being opened, a screen returns
  `{:push, name, screen, assigns}` or `{:switch_to, name, screen, assigns}`,
  and LiveView code passes `assigns:` to `push_screen/3` or
  `switch_screen/3`:

      def handle_event("open", event, screen) do
        {:push, :note, screen, note: MyApp.Notes.get(event.widget_id)}
      end

      push_screen(socket, :note, assigns: %{note: note})

  The assigns are merged into the target after it is mounted and before
  its `on_pre_enter/1` (docs/adr/R-019.md). They do not travel in the
  URL: a deep link, a reload or browser forward after a remount opens the
  target without them, so such a target must render an empty state.
  `pop_screen/2` takes no `assigns:`.

  "Back" on the first screen does nothing: `pop_screen/1` returns the
  socket unchanged and a `{:pop, screen}` request only stores the
  screen's new assigns.

  ## Routing

  With `:path`, each screen has a URL, so links, bookmarks, reloads and
  the browser's back and forward buttons work (docs/adr/R-017.md):

      use LiveViewNative.UI.ScreenHost,
        screens: [MyApp.Screens.Home, MyApp.Screens.Details],
        path: "/app"

  The first screen lives at the base path (`/app`), and every other screen
  at the base path plus its name (`/app/details`). With `path: "/"` the
  other screens live at `/details`.

  Route the base path and `base/:screen` to the same LiveView, in the
  same `live_session`:

      live "/app", MyAppWeb.ScreensLive
      live "/app/:screen", MyAppWeb.ScreensLive

  The host reads the screen from the request path, not from route params,
  so the param name does not matter. `:path` is the full path the browser
  shows, including any router scope. Endpoints mounted under a non-empty
  `script_name` are not supported.

  **URL to screen.** The host attaches a `:handle_params` hook and, when
  the LiveView defines no `handle_params/3`, a pass-through one; a
  LiveView that defines its own still gets every call, after the host's
  hook.

    * On mount (a link, a reload or a reconnect) the screen the URL names
      becomes current with an empty history. This is a page load, not a
      navigation: nothing animates, nothing is announced, focus does not
      move, and `:page_title` is that screen's title. Only that screen
      gets `on_pre_enter/1` and `on_enter/1`; a `lazy: true` first screen
      is not mounted when the URL names another screen.
    * Later (browser back or forward): a URL of the current screen does
      nothing. A URL of the newest screen in the history is a pop, with
      its reversed transition, return focus and announcement, exactly as
      in-app "Back". Any other screen's URL is a push.
    * An unknown URL, such as `/app/nope`, or `/app/home` for the first
      screen, shows the first screen and replaces the URL with the base
      path. It never raises and never creates an atom. On the first HTTP
      request this is a redirect to the base path.

  **Screen to URL.** After every navigation, whether a screen returned
  `{:push, …}`, `{:switch_to, …}` or `{:pop, …}` or a helper such as
  `push_screen/3` made it, the host pushes a patch to the new screen's
  URL. A push and a switch add a browser history entry; a pop replaces
  the current entry. A pop on an empty history pushes nothing. The patch
  carries the path only: the query string is dropped, and screens keep
  the params of the first mount.

  Rules and limits on a routed host:

    * `mount/3` cannot navigate: the URL chooses the first screen, and
      `push_screen/3`, `switch_screen/3` and `pop_screen/2` raise
      `ArgumentError` before the first `handle_params`. Navigate from
      `handle_params/3` or later. `current_screen/1` returns `nil` in
      `mount/3`.
    * The LiveView must be mounted by the router with `live/3`;
      `live_isolated/3` and a nested `live_render/3` raise.
    * The server cannot see the browser's history. In-app "Back" replaces
      the entry instead of going back, so the browser history then holds
      the previous screen's URL twice, and the next browser back press
      shows the same screen. Going back across a switch or several steps
      at once is a push.
    * A deep-linked screen starts with an empty history, so in-app "Back"
      does nothing there, while the browser back button leaves for the
      previous page.

  Accessibility: routing renders nothing. `.lvn-app`, `#lvn-screen` and
  `#lvn-announcer` get the same attributes as on a host without `:path`
  after the same navigation. Browser back returns focus to the opener and
  announces the title in the live region (WCAG 2.4.3, 4.1.3), and the
  page title follows every URL change, including a deep link
  (WCAG 2.4.2). The host adds no key handler, so the browser's own keys
  (`Alt+ArrowLeft`/`Alt+ArrowRight`, `Cmd+[`/`Cmd+]`) keep working and
  move between screens (WCAG 2.1.1, 2.1.4).

  ## Transitions

  Each navigation plays a transition (`LiveViewNative.UI.Transition`):

      use LiveViewNative.UI.ScreenHost,
        screens: [MyApp.Screens.Home, MyApp.Screens.Details],
        transition: LiveViewNative.UI.Transition.SlideTransition.new(direction: :left, duration: 300)

  A push or switch requested by a screen plays the `:transition` option,
  and a pop plays its reverse (a slide to the left comes back to the
  right). `push_screen/3`, `switch_screen/3` and `pop_screen/2` take
  `transition:` to choose another one for that call. See
  `LiveViewNative.UI.ScreenManager` for the rules.

  After a navigation, the screen container gets the classes and the one
  inline style of `LiveViewNative.UI.HTMLRenderer.transition_classes/1`
  and `transition_style/1`:

      <div class="lvn-screen lvn-transition lvn-transition--slide-left" id="lvn-screen"
           phx-hook="LvnScreen" tabindex="-1" style="--lvn-transition-duration:300ms"
           data-lvn-screen="details" data-lvn-nav="1">...</div>

  On mount and after a reconnect (`data-lvn-nav="0"`) nothing is added,
  so nothing animates on page load. `NoTransition` adds nothing either.
  The `LvnScreen` hook replays the animation once per navigation, after
  it has moved focus. The transition is visual only: the screen
  callbacks, the page title, the announcement and the focus move happen
  at the same time as without it.

  ## Page title

  `:page_title` is set to the current screen's title on mount and after
  every switch. A layout that renders `<.live_title>` or
  `<title>{assigns[:page_title]}</title>` shows it (WCAG 2.4.2). A
  `mount/3` that assigns its own `:page_title` wins only until the first
  switch. With nested managers it lists the titles of the whole active
  chain, innermost first (see "Nested managers").

  ## Nested managers

  A screen can hold child managers (`children:` in
  `LiveViewNative.UI.Screen`, "Nested managers" in
  `LiveViewNative.UI.ScreenManager`, and `docs/adr/R-018.md`). The host
  needs no option for it: the current screen's `render/1` embeds its
  child manager's current screen, and `ScreenManager.dispatch_event/3`
  routes each widget event to the screen that renders the widget. On top
  of that the host:

    * sets `data-lvn-nav` to `ScreenManager.navigations/1` plus
      `ScreenManager.nested_navigations/1` of its manager, so it goes up
      by one after every navigation, outer or nested, and the `LvnScreen`
      hook moves focus;
    * after a nested push or switch caused by a widget event, sets
      `data-lvn-focus` to the pressed widget when it is still shown (a
      tab button keeps focus). Otherwise there is no `data-lvn-focus` and
      the hook focuses `#lvn-screen`. After a nested pop it is the
      widget that opened the step (the child's
      `ScreenManager.return_focus/1`);
    * puts the title of the innermost screen of the active chain in the
      live region after every navigation, outer or nested;
    * sets `:page_title` to the titles of the active chain, innermost
      first, joined with `" – "`, for example
      `"Password – Security – Settings"`, on mount and after every
      navigation;
    * pushes no patch on a host with `:path` after a nested navigation
      (nested screens have no URL), and adds no transition class or style
      to `#lvn-screen`: a child manager records its transition as data
      only.

  `data-lvn-screen` stays the name of the host-level screen. "Back" on an
  empty child history does nothing and does not bubble to the host's
  history. Only the screens of the active chain are rendered; other
  screens, at any depth, are not in the DOM. Tab order is the pre-order
  of the composed tree, so a parent that places its own controls before
  the embedded child tree is read "outer controls, then the child
  screen". Two buttons shown at the same time must not use the same
  `action`, so an outer and a nested "back" button need different
  actions. A tab made of plain `Button`s has no selected state: show the
  current section by visible text such as a heading, not by styling
  alone. A host whose screens declare no `children:` renders exactly as
  before.

  ## Hotkeys

  A host binds hotkeys the way any App does: define `keymap/1` and give a
  `Button` an `action`. For "back" use a hotkey such as
  `Alt+Shift+ArrowLeft`. `Alt+ArrowLeft` is the browser's own history
  back key. On a host with `:path` (see "Routing") it goes back one
  screen; on a host without it, it leaves the page.

  ## Mounting

  A LiveView mounts twice per page load (disconnected, then connected).
  The first screen is always mounted on load, and its enter callbacks run
  once per mount, like `mount/3`. Every other screen follows its own
  `use LiveViewNative.UI.Screen` options (docs/adr/R-015.md):

    * `lazy: false` (the default): its `mount/2` runs on both page-load
      mounts, as for the first screen.
    * `lazy: true`: its `mount/2` runs on neither page-load mount, only
      on the first entry to the screen, just before `on_pre_enter/1`.
    * `retain: true` (the default): the screen keeps its assigns while it
      is not shown.
    * `retain: false`: its assigns are dropped once a switch away from it
      has finished, and its `mount/2` runs again on every later entry.

  Screen `mount/2` always receives the LiveView mount params, or `%{}`
  when the LiveView is not mounted at the router; a later mount gets the
  same params as the first. Whatever the options, only the current
  screen is rendered, so a screen that is not mounted never reaches the
  DOM.

  On a host with `:path`, the screen shown on load is the one the URL
  names instead of the first one, and a reconnect returns to that screen.
  The first screen is still mounted on load unless it has `lazy: true`,
  but gets no enter callback when the URL names another screen.

  ## Errors

  Compile time: the option checks above raise `ArgumentError`, and a
  module that defines `widget_tree/1` raises `CompileError`.

  Run time: programming mistakes raise `ArgumentError` and crash the
  LiveView, which recovers in LiveView's usual way: a `handle_event/3`
  that returns another value (the message names the module and the
  value), an unknown screen name, a switch to the current screen, or a
  navigation helper called on a socket without a screen manager. On a
  host with `:path` also: a mount outside the router, and a navigation
  helper called before the first `handle_params`. A URL never raises.

  ## Focus and announcements

  A switch removes the focused button with the old screen. So that
  keyboard and screen reader users keep their place, the host renders the
  current screen inside a focus container and adds a live region next to
  it, both inside the `.lvn-app` wrapper (docs/adr/R-063.md):

      <div class="lvn-app" ...>
        <div class="lvn-screen" id="lvn-screen" phx-hook="LvnScreen" tabindex="-1"
             data-lvn-screen="home" data-lvn-nav="2" data-lvn-focus="open">
          ...the current screen's widgets...
        </div>
        <div class="lvn-visually-hidden" id="lvn-announcer" role="status"
             aria-live="polite" aria-atomic="true">Home</div>
      </div>
      <div id="lvn-environment" phx-hook="LvnEnvironment" hidden></div>

    * The last element, a sibling of `.lvn-app`, is the hidden reporting
      element of `LiveViewNative.UI.App` for adaptive layouts
      (`docs/adr/R-093.md`). Screens adapt through the `Adaptive` and
      `SafeArea` widgets; they do not receive `:lvn_environment` in their
      own assigns.
    * `data-lvn-nav` is `LiveViewNative.UI.ScreenManager.navigations/1`
      plus `LiveViewNative.UI.ScreenManager.nested_navigations/1`.
      It is `0` on mount and goes up by one after every successful push,
      switch and pop, whether a screen event or `push_screen/2`,
      `switch_screen/2` or `pop_screen/1` caused it, and after every
      navigation of a nested manager. No other render changes it.
    * Without nested managers, `data-lvn-focus` is present only after a
      pop, and names the widget that opened the screen just left
      (`LiveViewNative.UI.ScreenManager.return_focus/1`). A push from
      `push_screen/2` records no widget, so its pop has no
      `data-lvn-focus`. After a nested navigation it follows the rules
      of "Nested managers".
    * The live region is empty after mount, and holds the title of the
      innermost screen of the active chain (the current screen on a host
      without nested managers) after each navigation. It stays the same
      element across switches, so screen readers announce the new text
      politely (WCAG 4.1.3). Give consecutive screens distinct titles: a
      title that does not change is not announced again.

  The `LvnScreen` hook in `priv/static/live_view_native_ui.js` moves focus
  when `data-lvn-nav` changes: to the element named by `data-lvn-focus`
  when it is inside the container and enabled, otherwise to the container
  itself. After a push or a switch the next Tab reaches the new screen's
  first control; after "back" focus is on the button that opened the
  screen (WCAG 2.4.3). The hook does not move focus on page load, on an
  event that does not navigate, on "back" from the first screen, or right
  after a LiveView reconnect. Register it together with `LvnHotkeys`:

      import {Hooks as LvnUiHooks} from "../../deps/live_view_native/priv/static/live_view_native_ui.js"

      let liveSocket = new LiveSocket("/live", Socket, {hooks: {...LvnUiHooks}})

  `LvnUiHooks` holds both `LvnHotkeys` and `LvnScreen`. Without the hook
  the announcement still works, because it is server-rendered, but focus
  falls to `<body>` on every switch, which fails WCAG 2.4.3.

  With `prefers-reduced-motion: reduce`, the stylesheet turns off every
  animation and transition under `.lvn-app`, and the hook does not
  replay one. Focus never waits for an animation. Every screen
  transition rule is styled under `.lvn-app`, so this rule covers them.

  One screen host per page is supported: the ids `lvn-screen` and
  `lvn-announcer` are fixed.

  ## Accessibility

    * Only the current screen exists in the DOM. There is no `hidden`,
      `aria-hidden` or `inert` subtree, so neither Tab nor a screen reader
      can reach a screen that is not shown (WCAG 1.3.1, 2.4.3).
    * The host adds the focus container and the live region described in
      "Focus and announcements", and nothing else: no key handler, and one
      inline style only, the transition duration
      (`--lvn-transition-duration`) after a navigation with a transition.
      The container has `tabindex="-1"`, so it is a focus
      target for script but not a Tab stop, and it has no `role` and no
      name, so the title is spoken once, by the live region. Roles,
      names, states, keyboard behaviour, contrast and reflow of the
      widgets are those of `LiveViewNative.UI.App` and
      `LiveViewNative.UI.HTMLRenderer` (WCAG 1.3.1, 1.4.x, 2.1.1, 2.1.2,
      4.1.2). Tab order is the screen tree's pre-order.
    * Focus moves to the new screen on push and switch, and returns to
      the opener on pop, including a pop by hotkey (WCAG 2.4.3).
    * Each switch announces the new screen's title (WCAG 4.1.3).
    * The live region is hidden with the clip pattern of
      `.lvn-visually-hidden`, not with `display: none`, so screen readers
      still read it. The container's focus outline is removed because it
      is not a control; every control keeps its focus indicator
      (WCAG 2.4.7).
    * The page title follows the current screen (WCAG 2.4.2).
    * A transition hides nothing: it adds no `aria-hidden`, `inert`,
      `hidden` or `aria-busy`, and the live region is a sibling of the
      animated container, so the announcement is never moved or hidden
      (WCAG 1.3.1, 4.1.2, 4.1.3). It adds no key handler and does not
      block input, so keys and hotkeys pressed during an animation work
      (WCAG 2.1.1, 2.1.4). It animates only `opacity` and `transform`,
      lasts at most 5000 ms and ends at full opacity, so contrast, focus
      indicators and reflow after it are unchanged (WCAG 1.4.3, 1.4.10,
      1.4.11, 2.2.2, 2.4.7). It is turned off with
      `prefers-reduced-motion: reduce` (WCAG 2.3.3).
  """

  require Logger

  alias LiveViewNative.UI.{HTMLRenderer, Screen, ScreenManager, Transition}
  alias LiveViewNative.UI.Transition.NoTransition

  @allowed_opts [:screens, :widgets, :transition, :path]

  # A screen name that is a safe URL segment (docs/adr/R-017.md).
  @segment_name ~r/\A[a-z][a-z0-9_]*\z/

  # The characters allowed in `:path`, besides the "/" separators.
  @path_chars ~r/\A[A-Za-z0-9_\-.~\/]*\z/

  @assign :lvn_screen_manager

  @doc """
  Turns a LiveView into a screen host. See the module documentation for
  `opts`.

  Raises `ArgumentError` at compile time when `use Phoenix.LiveView` has
  not been called first, for an unknown option, for a missing, empty or
  non-literal `:screens`, for a `:screens` item that is not a screen, for
  two screens with the same name, for a `:transition` that is not a
  literal transition struct or `new/1` call, for a `:path` that is not a
  literal string of the form described under "Options", for a screen name
  that is not a URL segment when `:path` is given, and for every case
  where `use LiveViewNative.UI.App` raises.
  """
  @spec __using__(keyword()) :: Macro.t()
  defmacro __using__(opts) do
    module = __CALLER__.module

    unless module && Keyword.has_key?(__CALLER__.macros, Phoenix.LiveView) do
      raise ArgumentError,
            "use LiveViewNative.UI.ScreenHost must come after use Phoenix.LiveView in " <>
              inspect(module)
    end

    {screens, transition, routing} = validate_opts!(opts, __CALLER__)
    app_opts = Keyword.take(opts, [:widgets])

    quote do
      use LiveViewNative.UI.App, unquote(app_opts)
      @lvn_ui_inner_wrap {LiveViewNative.UI.ScreenHost, :__wrap_screen__}
      @lvn_ui_screen_host %{screens: unquote(screens)}
      @lvn_ui_screen_transition unquote(Macro.escape(transition))
      @lvn_ui_screen_routing unquote(Macro.escape(routing))
      require Phoenix.LiveView
      Phoenix.LiveView.on_mount({LiveViewNative.UI.ScreenHost, :mount})

      import LiveViewNative.UI.ScreenHost,
        only: [
          push_screen: 2,
          push_screen: 3,
          switch_screen: 2,
          switch_screen: 3,
          pop_screen: 1,
          pop_screen: 2
        ],
        warn: false

      @before_compile LiveViewNative.UI.ScreenHost
    end
  end

  @doc false
  @spec __before_compile__(Macro.Env.t()) :: Macro.t()
  defmacro __before_compile__(env) do
    if Module.defines?(env.module, {:widget_tree, 1}) do
      raise CompileError,
        file: env.file,
        line: env.line,
        description:
          "#{inspect(env.module)} uses LiveViewNative.UI.ScreenHost, which defines " <>
            "widget_tree/1 for you; put the widgets in the screens' render/1"
    end

    handle_event =
      if Module.defines?(env.module, {:handle_event, 3}, :def) do
        quote generated: true do
          defoverridable handle_event: 3

          Kernel.def handle_event(handler, %LiveViewNative.UI.Event{} = event, socket) do
            LiveViewNative.UI.ScreenHost.__handle_event__(handler, event, socket)
          end

          Kernel.def handle_event(handler, params, socket) do
            super(handler, params, socket)
          end
        end
      else
        quote generated: true do
          Kernel.def handle_event(handler, %LiveViewNative.UI.Event{} = event, socket) do
            LiveViewNative.UI.ScreenHost.__handle_event__(handler, event, socket)
          end
        end
      end

    # LiveView calls `handle_params/3` after the hooks on every patch, so a
    # routed host must export it (docs/adr/R-017.md, Decision 2A).
    handle_params =
      if Module.get_attribute(env.module, :lvn_ui_screen_routing) != nil and
           not Module.defines?(env.module, {:handle_params, 3}, :def) do
        quote generated: true do
          Kernel.def(handle_params(_params, _uri, socket), do: {:noreply, socket})
        end
      end

    quote generated: true do
      @doc false
      Kernel.def(__lvn_ui_screen_host__(), do: @lvn_ui_screen_host)

      @doc false
      Kernel.def(__lvn_ui_screen_transition__(), do: @lvn_ui_screen_transition)

      @doc false
      Kernel.def(__lvn_ui_screen_routing__(), do: @lvn_ui_screen_routing)

      @doc false
      Kernel.def(widget_tree(assigns),
        do: LiveViewNative.UI.ScreenHost.__widget_tree__(assigns, __lvn_ui_app__().widgets)
      )

      unquote(handle_event)
      unquote(handle_params)
    end
  end

  @doc false
  # Registered by `use LiveViewNative.UI.ScreenHost`. Runs before the
  # LiveView's own `mount/3`, so that `mount/3` can already navigate.
  @spec on_mount(:mount, term(), term(), Phoenix.LiveView.Socket.t()) ::
          {:cont, Phoenix.LiveView.Socket.t()}
  def on_mount(:mount, params, _session, socket) do
    %{screens: modules} = socket.view.__lvn_ui_screen_host__()
    transition = socket.view.__lvn_ui_screen_transition__()
    routing = routing(socket)
    params = if is_map(params), do: params, else: %{}

    if routing && is_nil(socket.router) do
      raise ArgumentError,
            "#{inspect(socket.view)} uses :path, so it must be mounted with live/3 in the router"
    end

    # On a routed host no screen is current until the first handle_params
    # reads the URL (docs/adr/R-017.md, Decision 1A).
    start = if routing, do: :manual, else: :first

    manager =
      Enum.reduce(
        modules,
        ScreenManager.new(transition: transition, start: start),
        fn module, manager ->
          {:ok, screen} = Screen.new(module, params)
          ScreenManager.add(manager, screen)
        end
      )

    socket = put_manager(socket, manager)

    if routing do
      {:cont,
       Phoenix.LiveView.attach_hook(
         socket,
         :lvn_screen_routing,
         :handle_params,
         &__MODULE__.__handle_params__/3
       )}
    else
      {:cont, socket}
    end
  end

  @doc false
  # The `:handle_params` hook of a routed host (docs/adr/R-017.md,
  # Decision 4). The first call after a mount starts the manager at the
  # screen the URL names; later calls turn a URL change (browser back or
  # forward) into a pop or a push. An unknown path shows the first screen
  # and replaces the URL with the base path. Always continues, so the
  # LiveView's own `handle_params/3` and later hooks still run.
  @spec __handle_params__(map(), String.t(), Phoenix.LiveView.Socket.t()) ::
          {:cont, Phoenix.LiveView.Socket.t()}
  def __handle_params__(_params, uri, socket) do
    routing = routing(socket)
    manager = manager(socket)
    resolved = resolve(routing, uri)

    target =
      case resolved do
        {:ok, name} -> name
        :unknown -> routing.first
      end

    socket =
      case ScreenManager.current(manager) do
        nil ->
          put_manager(socket, ScreenManager.start(manager, target))

        %Screen{name: ^target} ->
          socket

        %Screen{} ->
          if List.last(ScreenManager.history(manager)) == target do
            {:ok, manager} = ScreenManager.pop(manager)
            put_manager(socket, manager)
          else
            put_manager(socket, ScreenManager.push(manager, target))
          end
      end

    socket =
      if resolved == :unknown,
        do: Phoenix.LiveView.push_patch(socket, to: routing.base, replace: true),
        else: socket

    {:cont, socket}
  end

  @doc false
  # Decides the patch that follows a navigation on a routed host
  # (docs/adr/R-017.md, Decision 4, "Screen to URL"): `nil` without
  # routing or when no navigation happened, otherwise the new current
  # screen's path, replacing the browser history entry after a pop.
  @spec __patch__(map() | nil, ScreenManager.t(), ScreenManager.t()) ::
          nil | {String.t(), keyword()}
  def __patch__(nil, _old, _new), do: nil

  def __patch__(routing, old, new) do
    if ScreenManager.navigations(new) == ScreenManager.navigations(old) do
      nil
    else
      path = Map.fetch!(routing.paths, ScreenManager.current(new).name)
      {path, replace: ScreenManager.last_navigation(new) == :pop}
    end
  end

  @doc false
  # The host's `widget_tree/1`. The result is validated, and its composites
  # expanded, by `LiveViewNative.UI.App` against the host's `:widgets`.
  # The child managers of the current screen get `widgets` for this render
  # only, so nested `~LVN` screens can use the host's composites
  # (docs/adr/R-036.md, D5).
  @spec __widget_tree__(map(), [module()] | nil) ::
          LiveViewNative.UI.Widget.t() | Phoenix.LiveView.Rendered.t()
  def __widget_tree__(assigns, widgets \\ nil) do
    %Screen{module: module} = screen = current_screen(assigns)
    module.render(ScreenManager.__screen_assigns__(screen, widgets))
  end

  @doc false
  # Called by `LiveViewNative.UI.App.__render__/2` through
  # `@lvn_ui_inner_wrap` (docs/adr/R-063.md, Decision 1). Puts the current
  # screen's HTML in the focus container and adds the live region next to
  # it, both inside the `.lvn-app` wrapper.
  @spec __wrap_screen__(iodata(), map()) :: iodata()
  def __wrap_screen__(html, assigns) do
    manager = manager!(assigns, :render)
    %Screen{name: name} = ScreenManager.current(manager)
    # Nested navigations count too, so focus moves after them
    # (docs/adr/R-018.md, Decision 3).
    navigations =
      ScreenManager.navigations(manager) + ScreenManager.nested_navigations(manager)

    nested? = ScreenManager.last_navigation_scope(manager) == :nested

    focus_id =
      if nested?,
        do: ScreenManager.nested_focus(manager),
        else: ScreenManager.return_focus(manager)

    focus =
      case focus_id do
        id when is_binary(id) and id != "" -> [{"data-lvn-focus", id}]
        _ -> []
      end

    # No transition on page load or after a reconnect (navigations == 0),
    # so nothing animates until the user navigates (docs/adr/R-016.md).
    # A child manager records its transition as data only (R-018).
    transition = if navigations > 0 and not nested?, do: ScreenManager.transition(manager)
    classes = if transition, do: HTMLRenderer.transition_classes(transition), else: []
    style = if transition, do: HTMLRenderer.transition_style(transition)

    attributes =
      Phoenix.HTML.attributes_escape(
        [
          class: Enum.join(["lvn-screen" | classes], " "),
          id: "lvn-screen",
          "phx-hook": "LvnScreen",
          tabindex: "-1"
        ] ++
          if(style, do: [style: style], else: []) ++
          [
            "data-lvn-screen": Atom.to_string(name),
            "data-lvn-nav": Integer.to_string(navigations)
          ] ++ focus
      )

    # The innermost screen of the active chain, after outer and nested
    # navigations alike (docs/adr/R-018.md, Decision 3). A hot reload
    # notice ("Compile error fixed", "Restarted: ...") is shown instead
    # until the next navigation (docs/adr/R-095.md, D6); without hot reload
    # there is no notice.
    announcement =
      case assigns[:lvn_hot_reload_notice] do
        {text, ^navigations} when is_binary(text) ->
          text

        _none ->
          if navigations == 0,
            do: "",
            else: List.last(ScreenManager.active_chain(manager)).title
      end

    [
      "<div",
      Phoenix.HTML.safe_to_string(attributes),
      ">",
      html,
      "</div>",
      ~s(<div class="lvn-visually-hidden" id="lvn-announcer" role="status" ),
      ~s(aria-live="polite" aria-atomic="true">),
      announcement |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string(),
      "</div>"
    ]
  end

  @doc false
  # The navigation count of the host's manager, outer and nested, as
  # `data-lvn-nav` shows it. A hot reload notice is tied to it
  # (docs/adr/R-095.md, D6).
  @spec __navigation_count__(map()) :: non_neg_integer()
  def __navigation_count__(assigns) do
    manager = manager!(assigns, :render)
    ScreenManager.navigations(manager) + ScreenManager.nested_navigations(manager)
  end

  @doc false
  # The host's `handle_event/3` clause for `%LiveViewNative.UI.Event{}`.
  @spec __handle_event__(String.t(), LiveViewNative.UI.Event.t(), Phoenix.LiveView.Socket.t()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def __handle_event__(handler, event, socket) do
    old = manager(socket)
    %{widgets: widgets} = socket.view.__lvn_ui_app__()

    # Routing sees the host's widgets, so an event from inside a composite
    # reaches the screen that rendered it; the stored manager keeps none
    # (docs/adr/R-036.md, D5).
    case ScreenManager.dispatch_event(ScreenManager.__put_widgets__(old, widgets), handler, event) do
      {:ok, manager} ->
        {:noreply, navigated(socket, old, ScreenManager.__put_widgets__(manager, nil))}

      {:error, :empty_history, manager} ->
        {:noreply, put_manager(socket, ScreenManager.__put_widgets__(manager, nil))}
    end
  end

  @doc """
  Records the current screen in the history and shows the screen named
  `name`, with `LiveViewNative.UI.ScreenManager.push/3`. Updates
  `:page_title` and returns the socket.

      def handle_info(:show_details, socket), do: {:noreply, push_screen(socket, :details)}

      push_screen(socket, :details, transition: FadeTransition.new(duration: 250))

  Options:

    * `:transition` - the transition of this navigation, a
      `LiveViewNative.UI.Transition` struct. Defaults to the host's
      `:transition` option.
    * `:assigns` - a map or keyword list with atom keys, merged into the
      target screen's assigns before its `on_pre_enter/1` (see
      "Navigation").

  On a host with `:path` it also pushes a patch to the new screen's URL,
  which adds a browser history entry (see "Routing").

  Raises `ArgumentError` for an unknown name, for the current screen's
  name, for an unknown option, for an invalid `:transition` or
  `:assigns`, when the
  socket does not belong to a screen host, and on a host with `:path`
  before its first `handle_params` (for example in `mount/3`).
  """
  @spec push_screen(Phoenix.LiveView.Socket.t(), atom(), keyword()) ::
          Phoenix.LiveView.Socket.t()
  def push_screen(socket, name, opts \\ []) do
    manager = manager!(socket, :push_screen)
    opts = check_helper_opts!("push_screen/3", opts, [:transition, :assigns])
    check_started!(socket, manager, "push_screen/3")
    navigated(socket, manager, ScreenManager.push(manager, name, opts))
  end

  @doc """
  Shows the screen named `name` and clears the history, with
  `LiveViewNative.UI.ScreenManager.switch_to/3`. Updates `:page_title` and
  returns the socket.

      def handle_info(:logged_out, socket), do: {:noreply, switch_screen(socket, :login)}

  Takes the same `:transition` and `:assigns` options as `push_screen/3`,
  pushes a patch that adds a browser history entry in the same way, and
  raises `ArgumentError` in the same cases.
  """
  @spec switch_screen(Phoenix.LiveView.Socket.t(), atom(), keyword()) ::
          Phoenix.LiveView.Socket.t()
  def switch_screen(socket, name, opts \\ []) do
    manager = manager!(socket, :switch_screen)
    opts = check_helper_opts!("switch_screen/3", opts, [:transition, :assigns])
    check_started!(socket, manager, "switch_screen/3")
    navigated(socket, manager, ScreenManager.switch_to(manager, name, opts))
  end

  @doc """
  Goes back one step, with `LiveViewNative.UI.ScreenManager.pop/2`.
  Updates `:page_title` and returns the socket.

  Options:

    * `:transition` - the transition of this navigation. Defaults to the
      reverse of the transition the push of this step played
      (`LiveViewNative.UI.Transition.reverse/1`).

  On a host with `:path` it also pushes a patch to the new screen's URL
  that replaces the current browser history entry (see "Routing").

  On an empty history (the first screen) it returns the socket unchanged,
  pushes no patch and does not raise. Raises `ArgumentError` for an
  unknown option, for an invalid `:transition`, when the socket does not
  belong to a screen host, and on a host with `:path` before its first
  `handle_params`.
  """
  @spec pop_screen(Phoenix.LiveView.Socket.t(), keyword()) :: Phoenix.LiveView.Socket.t()
  def pop_screen(socket, opts \\ []) do
    manager = manager!(socket, :pop_screen)
    opts = check_helper_opts!("pop_screen/2", opts, [:transition])
    check_started!(socket, manager, "pop_screen/2")

    case ScreenManager.pop(manager, opts) do
      {:ok, new} -> navigated(socket, manager, new)
      {:error, :empty_history} -> socket
    end
  end

  @doc """
  Returns the screen manager of a screen host, from its socket or its
  assigns.

  Raises `ArgumentError` when there is no manager, for example for a
  LiveView that does not use `LiveViewNative.UI.ScreenHost`.
  """
  @spec manager(Phoenix.LiveView.Socket.t() | map()) :: ScreenManager.t()
  def manager(socket_or_assigns), do: manager!(socket_or_assigns, :manager)

  @doc """
  Returns the current screen of a screen host, with its latest assigns,
  from its socket or its assigns.

  Returns `nil` on a host with `:path` before its first `handle_params`,
  for example in `mount/3`, because the URL has not chosen a screen yet.

  Raises `ArgumentError` in the same cases as `manager/1`.
  """
  @spec current_screen(Phoenix.LiveView.Socket.t() | map()) :: Screen.t() | nil
  def current_screen(socket_or_assigns) do
    socket_or_assigns |> manager!(:current_screen) |> ScreenManager.current()
  end

  # Private helpers

  defp manager!(%Phoenix.LiveView.Socket{assigns: assigns}, fun), do: manager!(assigns, fun)
  defp manager!(%{@assign => manager}, _fun), do: manager

  defp manager!(other, fun) do
    got = if is_map(other), do: "a map without #{inspect(@assign)}", else: inspect(other)

    raise ArgumentError,
          "#{fun} expects the socket or the assigns of a LiveView that uses " <>
            "LiveViewNative.UI.ScreenHost, got: #{got}"
  end

  # The navigation helpers take `:transition`, and `push_screen/3` and
  # `switch_screen/3` also `:assigns` (docs/adr/R-019.md, A3). Checked here
  # so that the message names the helper the caller used.
  defp check_helper_opts!(fun_arity, opts, allowed) do
    unless is_list(opts) and Keyword.keyword?(opts) do
      raise ArgumentError,
            "#{fun_arity} expects a keyword list of options, got: #{inspect(opts)}"
    end

    case Keyword.keys(opts) -- allowed do
      [] ->
        :ok

      [key | _] ->
        raise ArgumentError,
              "#{fun_arity} got the unknown option #{inspect(key)}, allowed options are: " <>
                inspect(allowed)
    end

    case Keyword.fetch(opts, :assigns) do
      {:ok, assigns} ->
        unless Screen.__valid_assigns__(assigns) do
          raise ArgumentError,
                "#{fun_arity} expects :assigns to be a map or keyword list with atom keys, " <>
                  "got: #{inspect(assigns)}"
        end

      :error ->
        :ok
    end

    case Keyword.fetch(opts, :transition) do
      {:ok, transition} ->
        unless Transition.transition?(transition) do
          raise ArgumentError,
                "#{fun_arity} expects :transition to be a LiveViewNative.UI.Transition " <>
                  "struct (NoTransition, FadeTransition, SlideTransition or SwapTransition) " <>
                  "with valid fields, got: #{inspect(transition)}"
        end

      :error ->
        :ok
    end

    opts
  end

  # On a routed host before the first handle_params no screen is current,
  # so there is no title yet (docs/adr/R-017.md). The title lists the
  # active chain, innermost first (docs/adr/R-018.md, Decision 3); for a
  # flat host it is the current screen's title.
  #
  # Every stored manager passes here, so the commands the screens queued
  # are taken from it and handed to `LiveViewNative.UI.App`, which runs
  # them once the current callback has returned (docs/adr/R-040.md, D2).
  defp put_manager(socket, manager) do
    {manager, commands} = ScreenManager.__take_commands__(manager)

    socket =
      case ScreenManager.active_chain(manager) do
        [] ->
          Phoenix.Component.assign(socket, lvn_screen_manager: manager)

        chain ->
          title = chain |> Enum.reverse() |> Enum.map_join(" – ", & &1.title)
          Phoenix.Component.assign(socket, lvn_screen_manager: manager, page_title: title)
      end

    Enum.reduce(commands, socket, fn {path, command}, socket ->
      LiveViewNative.UI.App.__command__(socket, command, path)
    end)
  end

  @doc false
  # Delivers a service result or selection to the screen at `path`, which
  # queued the command (docs/adr/R-040.md, D3). A screen that is no longer
  # on the active chain does not get it.
  @spec __service_event__(
          [atom(), ...],
          String.t(),
          LiveViewNative.UI.Event.t(),
          Phoenix.LiveView.Socket.t()
        ) :: Phoenix.LiveView.Socket.t()
  def __service_event__(path, handler, event, socket) do
    old = manager(socket)
    %{widgets: widgets} = socket.view.__lvn_ui_app__()

    case ScreenManager.__dispatch_to__(
           ScreenManager.__put_widgets__(old, widgets),
           path,
           handler,
           event
         ) do
      {:ok, manager} ->
        navigated(socket, old, ScreenManager.__put_widgets__(manager, nil))

      {:error, :empty_history, manager} ->
        put_manager(socket, ScreenManager.__put_widgets__(manager, nil))

      {:error, :not_active, _manager} ->
        Logger.info(
          "#{inspect(socket.view)} dropped a service result for " <>
            "#{inspect(event.widget_id)} (:screen_not_active)"
        )

        socket
    end
  end

  # Stores the manager after a navigation and, on a routed host, pushes
  # the patch that `__patch__/3` decides.
  defp navigated(socket, old, new) do
    socket = put_manager(socket, new)

    case __patch__(routing(socket), old, new) do
      nil -> socket
      {path, replace: replace} -> Phoenix.LiveView.push_patch(socket, to: path, replace: replace)
    end
  end

  defp routing(%Phoenix.LiveView.Socket{view: view}) when is_atom(view) and not is_nil(view) do
    # `function_exported?/3` is false for a module that is not loaded yet.
    if Code.ensure_loaded?(view) and function_exported?(view, :__lvn_ui_screen_routing__, 0),
      do: view.__lvn_ui_screen_routing__()
  end

  defp routing(_socket), do: nil

  # Option 4A of docs/adr/R-017.md: on a routed host the URL chooses the
  # first screen, so the helpers cannot navigate before it is read.
  defp check_started!(socket, manager, fun_arity) do
    if routing(socket) && ScreenManager.current(manager) == nil do
      raise ArgumentError,
            "#{fun_arity} cannot navigate before the screen host has read the URL: on a host " <>
              "with :path the URL chooses the first screen; navigate from handle_params/3 " <>
              "or later"
    end

    :ok
  end

  # Maps a request URI to a screen name, or `:unknown`. Only the names
  # known at compile time are looked up, so no atom is ever created from
  # the path. The query string is ignored.
  defp resolve(routing, uri) do
    case segments(uri) do
      {:ok, segments} ->
        base = routing.base_segments

        case Enum.split(segments, length(base)) do
          {^base, []} -> {:ok, routing.first}
          {^base, [segment]} -> Map.fetch(routing.segments, segment) |> known()
          _ -> :unknown
        end

      :error ->
        :unknown
    end
  end

  defp known({:ok, name}), do: {:ok, name}
  defp known(:error), do: :unknown

  defp segments(uri) do
    path = URI.parse(uri).path || "/"

    {:ok,
     path
     |> String.split("/", trim: true)
     |> Enum.map(&URI.decode/1)}
  rescue
    ArgumentError -> :error
  end

  # Compile-time option checks

  defp validate_opts!(opts, caller) do
    unless is_list(opts) and Keyword.keyword?(opts) do
      raise ArgumentError,
            "use LiveViewNative.UI.ScreenHost expects a keyword list of options, got: " <>
              Macro.to_string(opts)
    end

    case Keyword.keys(opts) -- @allowed_opts do
      [] ->
        :ok

      [key | _] ->
        raise ArgumentError,
              "use LiveViewNative.UI.ScreenHost got the unknown option #{inspect(key)}, " <>
                "allowed options are: #{inspect(@allowed_opts)}"
    end

    screens =
      case Keyword.get(opts, :screens) do
        empty when empty in [nil, []] ->
          raise ArgumentError,
                "use LiveViewNative.UI.ScreenHost requires :screens, a non-empty literal list " <>
                  "of modules that use LiveViewNative.UI.Screen"

        list when is_list(list) ->
          list |> Enum.map(&screen_module!(Macro.expand(&1, caller))) |> check_unique!()

        other ->
          raise ArgumentError,
                "use LiveViewNative.UI.ScreenHost expects :screens to be a literal list of " <>
                  "screen modules, got: #{Macro.to_string(other)}"
      end

    transition =
      case Keyword.fetch(opts, :transition) do
        {:ok, ast} -> transition!(ast, caller)
        :error -> %NoTransition{}
      end

    routing =
      case Keyword.fetch(opts, :path) do
        {:ok, ast} -> routing!(path!(ast), screens)
        :error -> nil
      end

    {screens, transition, routing}
  end

  # The checks of docs/adr/R-017.md, Decision 1, in order.
  defp path!(path) when is_binary(path) do
    cond do
      not String.starts_with?(path, "/") ->
        raise ArgumentError,
              "use LiveViewNative.UI.ScreenHost expects :path to start with \"/\", got: " <>
                inspect(path)

      path != "/" and String.ends_with?(path, "/") ->
        raise ArgumentError,
              "use LiveViewNative.UI.ScreenHost expects :path to have no trailing \"/\", got: " <>
                inspect(path)

      String.contains?(path, "//") or not Regex.match?(@path_chars, path) ->
        raise ArgumentError,
              "use LiveViewNative.UI.ScreenHost expects :path to be a plain path with " <>
                "non-empty segments of A-Z a-z 0-9 _ - . ~ and no query or fragment, got: " <>
                inspect(path)

      true ->
        path
    end
  end

  defp path!(ast) do
    raise ArgumentError,
          "use LiveViewNative.UI.ScreenHost expects :path to be a literal string such as " <>
            "\"/app\", got: #{Macro.to_string(ast)}"
  end

  # Builds the routing map stored in the module (docs/adr/R-017.md,
  # Decision 1). `segments` maps the URL segment of every screen but the
  # first to its existing atom, so a lookup never creates an atom.
  defp routing!(base, [first_module | _] = modules) do
    names =
      Enum.map(modules, fn module ->
        name = module.__screen__().name

        unless Regex.match?(@segment_name, Atom.to_string(name)) do
          raise ArgumentError,
                "use LiveViewNative.UI.ScreenHost: with :path, every screen name must be a URL " <>
                  "segment matching ~r/\\A[a-z][a-z0-9_]*\\z/, got #{inspect(name)} " <>
                  "(#{inspect(module)})"
        end

        name
      end)

    first = first_module.__screen__().name
    prefix = if base == "/", do: "", else: base

    paths =
      Map.new(names, fn
        ^first -> {first, base}
        name -> {name, prefix <> "/" <> Atom.to_string(name)}
      end)

    %{
      base: base,
      base_segments: String.split(base, "/", trim: true),
      first: first,
      paths: paths,
      segments: for(name <- names, name != first, into: %{}, do: {Atom.to_string(name), name})
    }
  end

  # Accepts a literal `%Module{...}` or a `Module.new(...)` call with a
  # literal keyword list, where `Module` is one of the four transition
  # modules, and builds the struct at compile time (docs/adr/R-016.md).
  # Errors raised by `new/1` propagate; they already name the problem.
  defp transition!(ast, caller) do
    case build_transition(ast, caller) do
      {:ok, transition} ->
        if Transition.transition?(transition), do: transition, else: raise_transition!(ast)

      :error ->
        raise_transition!(ast)
    end
  end

  # The `with` blocks return :error and transition!/2 raises, so no `else`
  # clause only raises: Elixir 1.17 compiles `else` into an anonymous
  # function, which Dialyzer reports when it never returns.
  defp build_transition({:%, _, [alias_ast, {:%{}, _, fields}]}, caller) do
    with module when module != nil <- transition_module(alias_ast, caller),
         true <- Macro.quoted_literal?(fields) and Keyword.keyword?(fields) do
      build_struct(module, fields)
    else
      _ -> :error
    end
  end

  defp build_transition({{:., _, [alias_ast, :new]}, _, args}, caller) when length(args) <= 1 do
    with module when module != nil <- transition_module(alias_ast, caller),
         true <- Macro.quoted_literal?(args) do
      {:ok, apply(module, :new, args)}
    else
      _ -> :error
    end
  end

  defp build_transition(_ast, _caller), do: :error

  defp transition_module(alias_ast, caller) do
    module = Macro.expand(alias_ast, caller)
    if module in Transition.modules(), do: module
  end

  defp build_struct(module, fields) do
    {:ok, struct!(module, fields)}
  rescue
    KeyError -> :error
  end

  defp raise_transition!(ast) do
    modules = Enum.map_join(Transition.modules(), ", ", &inspect/1)

    raise ArgumentError,
          "use LiveViewNative.UI.ScreenHost expects :transition to be a literal %Module{} or " <>
            "Module.new(...) call on one of #{modules}, got: #{Macro.to_string(ast)}"
  end

  defp screen_module!(module) do
    if is_atom(module) and match?({:module, _}, Code.ensure_compiled(module)) and
         function_exported?(module, :__screen__, 0) do
      module
    else
      raise ArgumentError,
            "use LiveViewNative.UI.ScreenHost: #{Macro.to_string(module)} in :screens is not " <>
              "a screen, add `use LiveViewNative.UI.Screen, name: ..., title: ...` to it"
    end
  end

  defp check_unique!(modules) do
    Enum.reduce(modules, %{}, fn module, seen ->
      name = module.__screen__().name

      case seen do
        %{^name => first} ->
          raise ArgumentError,
                "use LiveViewNative.UI.ScreenHost: #{inspect(first)} and #{inspect(module)} " <>
                  "in :screens are both named #{inspect(name)}, screen names must be unique"

        _ ->
          Map.put(seen, name, module)
      end
    end)

    modules
  end
end
