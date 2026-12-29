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
      untouched.

  A widget event for a widget that is not on the current screen is
  rejected by `LiveViewNative.UI.App` with `:unknown_widget`, so a forged
  event cannot reach a screen that is not shown.

  ## Navigation

  A screen asks for navigation by returning `{:push, name, screen}`,
  `{:switch_to, name, screen}` or `{:pop, screen}` from its
  `handle_event/3` (see `LiveViewNative.UI.Screen`). LiveView code, for
  example in `handle_info/2`, uses `push_screen/3`, `switch_screen/3` and
  `pop_screen/2`, which `use LiveViewNative.UI.ScreenHost` imports.

  "Back" on the first screen does nothing: `pop_screen/1` returns the
  socket unchanged and a `{:pop, screen}` request only stores the
  screen's new assigns.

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
  switch.

  ## Hotkeys

  A host binds hotkeys the way any App does: define `keymap/1` and give a
  `Button` an `action`. For "back" use a hotkey such as
  `Alt+Shift+ArrowLeft`. `Alt+ArrowLeft` is the browser's own history
  back key, and the browser back button is R-017.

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

  ## Errors

  Compile time: the option checks above raise `ArgumentError`, and a
  module that defines `widget_tree/1` raises `CompileError`.

  Run time: programming mistakes raise `ArgumentError` and crash the
  LiveView, which recovers in LiveView's usual way: a `handle_event/3`
  that returns another value (the message names the module and the
  value), an unknown screen name, a switch to the current screen, or a
  navigation helper called on a socket without a screen manager.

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

    * `data-lvn-nav` is `LiveViewNative.UI.ScreenManager.navigations/1`.
      It is `0` on mount and goes up by one after every successful push,
      switch and pop, whether a screen event or `push_screen/2`,
      `switch_screen/2` or `pop_screen/1` caused it. No other render
      changes it.
    * `data-lvn-focus` is present only after a pop, and names the widget
      that opened the screen just left
      (`LiveViewNative.UI.ScreenManager.return_focus/1`). A push from
      `push_screen/2` records no widget, so its pop has no
      `data-lvn-focus`.
    * The live region is empty after mount, and holds the current screen's
      title after each navigation. It stays the same element across
      switches, so screen readers announce the new text politely
      (WCAG 4.1.3). Give consecutive screens distinct titles: a title that
      does not change is not announced again.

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

  alias LiveViewNative.UI.{HTMLRenderer, Screen, ScreenManager, Transition}
  alias LiveViewNative.UI.Transition.NoTransition

  @allowed_opts [:screens, :widgets, :transition]

  @assign :lvn_screen_manager

  @doc """
  Turns a LiveView into a screen host. See the module documentation for
  `opts`.

  Raises `ArgumentError` at compile time when `use Phoenix.LiveView` has
  not been called first, for an unknown option, for a missing, empty or
  non-literal `:screens`, for a `:screens` item that is not a screen, for
  two screens with the same name, for a `:transition` that is not a
  literal transition struct or `new/1` call, and for every case where
  `use LiveViewNative.UI.App` raises.
  """
  @spec __using__(keyword()) :: Macro.t()
  defmacro __using__(opts) do
    module = __CALLER__.module

    unless module && Keyword.has_key?(__CALLER__.macros, Phoenix.LiveView) do
      raise ArgumentError,
            "use LiveViewNative.UI.ScreenHost must come after use Phoenix.LiveView in " <>
              inspect(module)
    end

    {screens, transition} = validate_opts!(opts, __CALLER__)
    app_opts = Keyword.take(opts, [:widgets])

    quote do
      use LiveViewNative.UI.App, unquote(app_opts)
      @lvn_ui_inner_wrap {LiveViewNative.UI.ScreenHost, :__wrap_screen__}
      @lvn_ui_screen_host %{screens: unquote(screens)}
      @lvn_ui_screen_transition unquote(Macro.escape(transition))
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

    quote generated: true do
      @doc false
      Kernel.def(__lvn_ui_screen_host__(), do: @lvn_ui_screen_host)

      @doc false
      Kernel.def(__lvn_ui_screen_transition__(), do: @lvn_ui_screen_transition)

      @doc false
      Kernel.def(widget_tree(assigns), do: LiveViewNative.UI.ScreenHost.__widget_tree__(assigns))

      unquote(handle_event)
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
    params = if is_map(params), do: params, else: %{}

    manager =
      Enum.reduce(modules, ScreenManager.new(transition: transition), fn module, manager ->
        {:ok, screen} = Screen.new(module, params)
        ScreenManager.add(manager, screen)
      end)

    {:cont, put_manager(socket, manager)}
  end

  @doc false
  # The host's `widget_tree/1`. The result is validated by
  # `LiveViewNative.UI.App` against the host's `:widgets`.
  @spec __widget_tree__(map()) :: LiveViewNative.UI.Widget.t() | Phoenix.LiveView.Rendered.t()
  def __widget_tree__(assigns) do
    %Screen{module: module, assigns: screen_assigns} = current_screen(assigns)
    module.render(screen_assigns)
  end

  @doc false
  # Called by `LiveViewNative.UI.App.__render__/2` through
  # `@lvn_ui_inner_wrap` (docs/adr/R-063.md, Decision 1). Puts the current
  # screen's HTML in the focus container and adds the live region next to
  # it, both inside the `.lvn-app` wrapper.
  @spec __wrap_screen__(iodata(), map()) :: iodata()
  def __wrap_screen__(html, assigns) do
    manager = manager!(assigns, :render)
    %Screen{name: name, title: title} = ScreenManager.current(manager)
    navigations = ScreenManager.navigations(manager)

    focus =
      case ScreenManager.return_focus(manager) do
        id when is_binary(id) and id != "" -> [{"data-lvn-focus", id}]
        _ -> []
      end

    # No transition on page load or after a reconnect (navigations == 0),
    # so nothing animates until the user navigates (docs/adr/R-016.md).
    transition = if navigations > 0, do: ScreenManager.transition(manager)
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

    announcement = if navigations == 0, do: "", else: title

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
  # The host's `handle_event/3` clause for `%LiveViewNative.UI.Event{}`.
  @spec __handle_event__(String.t(), LiveViewNative.UI.Event.t(), Phoenix.LiveView.Socket.t()) ::
          {:noreply, Phoenix.LiveView.Socket.t()}
  def __handle_event__(handler, event, socket) do
    case ScreenManager.dispatch_event(manager(socket), handler, event) do
      {:ok, manager} -> {:noreply, put_manager(socket, manager)}
      {:error, :empty_history, manager} -> {:noreply, put_manager(socket, manager)}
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

  Raises `ArgumentError` for an unknown name, for the current screen's
  name, for an unknown option, for an invalid `:transition`, and when the
  socket does not belong to a screen host.
  """
  @spec push_screen(Phoenix.LiveView.Socket.t(), atom(), keyword()) ::
          Phoenix.LiveView.Socket.t()
  def push_screen(socket, name, opts \\ []) do
    manager = manager!(socket, :push_screen)
    opts = check_helper_opts!("push_screen/3", opts)
    put_manager(socket, ScreenManager.push(manager, name, opts))
  end

  @doc """
  Shows the screen named `name` and clears the history, with
  `LiveViewNative.UI.ScreenManager.switch_to/3`. Updates `:page_title` and
  returns the socket.

      def handle_info(:logged_out, socket), do: {:noreply, switch_screen(socket, :login)}

  Takes the same `:transition` option as `push_screen/3`, and raises
  `ArgumentError` in the same cases.
  """
  @spec switch_screen(Phoenix.LiveView.Socket.t(), atom(), keyword()) ::
          Phoenix.LiveView.Socket.t()
  def switch_screen(socket, name, opts \\ []) do
    manager = manager!(socket, :switch_screen)
    opts = check_helper_opts!("switch_screen/3", opts)
    put_manager(socket, ScreenManager.switch_to(manager, name, opts))
  end

  @doc """
  Goes back one step, with `LiveViewNative.UI.ScreenManager.pop/2`.
  Updates `:page_title` and returns the socket.

  Options:

    * `:transition` - the transition of this navigation. Defaults to the
      reverse of the transition the push of this step played
      (`LiveViewNative.UI.Transition.reverse/1`).

  On an empty history (the first screen) it returns the socket unchanged
  and does not raise. Raises `ArgumentError` for an unknown option, for
  an invalid `:transition`, and when the socket does not belong to a
  screen host.
  """
  @spec pop_screen(Phoenix.LiveView.Socket.t(), keyword()) :: Phoenix.LiveView.Socket.t()
  def pop_screen(socket, opts \\ []) do
    manager = manager!(socket, :pop_screen)
    opts = check_helper_opts!("pop_screen/2", opts)

    case ScreenManager.pop(manager, opts) do
      {:ok, manager} -> put_manager(socket, manager)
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

  Raises `ArgumentError` in the same cases as `manager/1`.
  """
  @spec current_screen(Phoenix.LiveView.Socket.t() | map()) :: Screen.t()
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

  # The navigation helpers take only `:transition`. Checked here so that
  # the message names the helper the caller used.
  defp check_helper_opts!(fun_arity, opts) do
    unless is_list(opts) and Keyword.keyword?(opts) do
      raise ArgumentError,
            "#{fun_arity} expects a keyword list of options, got: #{inspect(opts)}"
    end

    case Keyword.keys(opts) -- [:transition] do
      [] ->
        :ok

      [key | _] ->
        raise ArgumentError,
              "#{fun_arity} got the unknown option #{inspect(key)}, allowed options are: " <>
                inspect([:transition])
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

  defp put_manager(socket, manager) do
    Phoenix.Component.assign(socket,
      lvn_screen_manager: manager,
      page_title: ScreenManager.current(manager).title
    )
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

    {screens, transition}
  end

  # Accepts a literal `%Module{...}` or a `Module.new(...)` call with a
  # literal keyword list, where `Module` is one of the four transition
  # modules, and builds the struct at compile time (docs/adr/R-016.md).
  # Errors raised by `new/1` propagate; they already name the problem.
  defp transition!(ast, caller) do
    transition =
      case ast do
        {:%, _, [alias_ast, {:%{}, _, fields}]} ->
          with module when module != nil <- transition_module(alias_ast, caller),
               true <- Macro.quoted_literal?(fields) and Keyword.keyword?(fields),
               {:ok, struct} <- build_struct(module, fields) do
            struct
          else
            _ -> raise_transition!(ast)
          end

        {{:., _, [alias_ast, :new]}, _, args} when length(args) <= 1 ->
          with module when module != nil <- transition_module(alias_ast, caller),
               true <- Macro.quoted_literal?(args) do
            apply(module, :new, args)
          else
            _ -> raise_transition!(ast)
          end

        _ ->
          raise_transition!(ast)
      end

    if Transition.transition?(transition), do: transition, else: raise_transition!(ast)
  end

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
