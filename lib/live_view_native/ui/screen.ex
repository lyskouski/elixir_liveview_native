defmodule LiveViewNative.UI.Screen do
  @moduledoc """
  A named screen: a module with a name, a title, its own assigns, a
  `c:render/1` that returns a widget tree, an event handler and four
  lifecycle callbacks, in the style of Kivy's `Screen`. See
  `docs/adr/R-012.md`.

  A screen's state is a `%LiveViewNative.UI.Screen{}` struct, not a
  `Phoenix.LiveView.Socket`. Every function in this module is a plain call
  that needs no LiveView, endpoint or process. Keeping screens and history
  (`LiveViewNative.UI.ScreenManager`, R-013), hosting them in a LiveView
  (`LiveViewNative.UI.ScreenHost`, R-014) and describing transitions
  (`LiveViewNative.UI.Transition`, R-016) are built on top of the
  functions here.

  ## Usage

      defmodule MyApp.Screens.Login do
        use LiveViewNative.UI.Screen, name: :login, title: "Log in"

        alias LiveViewNative.UI.Widget

        @impl LiveViewNative.UI.Screen
        def mount(params, screen) do
          {:ok, assign(screen, user: params["user"] || "", attempts: 0)}
        end

        @impl LiveViewNative.UI.Screen
        def render(assigns) do
          Widget.new("Column", [], [
            Widget.new("Text", [id: "user"], [assigns.user]),
            Widget.new("Button", id: "go", label: "Log in", events: [on_press: "submit"])
          ])
        end

        @impl LiveViewNative.UI.Screen
        def handle_event("submit", _event, screen) do
          {:noreply, update(screen, :attempts, &(&1 + 1))}
        end
      end

      {:ok, screen} = LiveViewNative.UI.Screen.new(MyApp.Screens.Login, %{"user" => "ada"})
      {nil, screen} = LiveViewNative.UI.Screen.switch(nil, screen)
      {:ok, tree} = LiveViewNative.UI.Screen.tree(screen)

  `c:render/1` may also return a `~LVN` template:

      import LiveViewNative.Component, only: [sigil_LVN: 2]

      def render(assigns) do
        ~LVN\"""
        <Column><Text id="user">{@user}</Text></Column>
        \"""
      end

  `use LiveViewNative.UI.Screen` imports `assign/2`, `assign/3` and
  `update/3` from this module. They work on the screen struct, not on a
  socket. A module that also imports `Phoenix.Component` must qualify the
  calls.

  ## Options

  Options are checked at compile time. Anything wrong raises
  `ArgumentError` with a message that names the problem.

    * `:name` (required) - a literal atom other than `nil`, `true` and
      `false`, such as `:login`.
    * `:title` (required) - literal, non-blank text that describes the
      screen, such as `"Log in"`. Every screen needs one, so it can be
      announced and used as the page title (WCAG 2.4.2).
    * `:retain` - a literal `true` or `false`, default `true`. With
      `true` the screen keeps its assigns while it is not shown. With
      `false` a manager drops its assigns once a switch away from it has
      finished (after its `c:on_leave/1`), and mounts it again with the
      params it was first built with on its next entry.
    * `:lazy` - a literal `true` or `false`, default `false`. With `true`
      `new/2` does not call `c:mount/2`; the screen is mounted on its
      first entry, just before `c:on_pre_enter/1`.

    * `:children` - a literal list of unique atoms, default `[]`. Each
      atom names the assign that holds a child
      `LiveViewNative.UI.ScreenManager` and makes this screen a parent
      (see "Nested managers" below and `docs/adr/R-018.md`).

  `:retain` and `:lazy` are independent: `retain: false, lazy: true`
  mounts the screen on every entry and keeps no state while it is
  hidden. See `docs/adr/R-015.md`.

      defmodule MyApp.Screens.Checkout do
        use LiveViewNative.UI.Screen, name: :checkout, title: "Checkout", retain: false
        # ...
      end

  A module that does not define a public `render/1` fails to compile with
  `CompileError`.

  ## Nested managers

  A screen can hold its own `LiveViewNative.UI.ScreenManager`, as a Kivy
  `Screen` can hold a `ScreenManager`: tabs, a wizard inside a settings
  page, or a drill-down list inside one tab. Declare the assign that
  holds it with `:children`, build the manager in `c:mount/2`, and place
  its current screen in your own tree with
  `LiveViewNative.UI.ScreenManager.render/1`:

      defmodule MyApp.Screens.Settings do
        use LiveViewNative.UI.Screen, name: :settings, title: "Settings", children: [:tabs]

        alias LiveViewNative.UI.{Screen, ScreenManager, Widget}

        @impl LiveViewNative.UI.Screen
        def mount(params, screen) do
          {:ok, profile} = Screen.new(MyApp.Screens.Profile, params)
          {:ok, security} = Screen.new(MyApp.Screens.Security, params)
          tabs = ScreenManager.new() |> ScreenManager.add(profile) |> ScreenManager.add(security)
          {:ok, assign(screen, :tabs, tabs)}
        end

        @impl LiveViewNative.UI.Screen
        def render(assigns) do
          Widget.new("Column", [], [
            Widget.new("Button", id: "tab-security", label: "Security", events: [on_press: "tab"]),
            ScreenManager.render(assigns.tabs)
          ])
        end

        @impl LiveViewNative.UI.Screen
        def handle_event("tab", _event, screen) do
          {:noreply, update(screen, :tabs, &ScreenManager.switch_to(&1, :security))}
        end
      end

  Rules:

    * The child manager is a plain value in `assigns`, so callbacks still
      change only `assigns`.
    * A parent must return a `%LiveViewNative.UI.Widget{}` tree from
      `c:render/1`, because a widget cannot be placed inside a `~LVN`
      template.
    * The child manager's first screen is entered (`on_pre_enter/1`,
      `on_enter/1`) when the parent builds the manager, normally in the
      parent's `c:mount/2`. Entering or leaving the parent runs no
      callback on the child's screens, as in Kivy.
    * `retain: false` on a parent drops its assigns, including the child
      manager, after the parent is left. The next `c:mount/2` builds the
      child manager again, with an empty history.
    * Widget ids must be unique across every level that is shown.

  `LiveViewNative.UI.ScreenManager` ("Nested managers") routes events to
  the screen that owns the widget and keeps each history independent.

  ## Callbacks

    * `c:render/1` (required) - returns a `%LiveViewNative.UI.Widget{}` or a
      `~LVN` template, like `c:LiveViewNative.UI.App.widget_tree/1`.
    * `c:mount/2` - runs in `new/2`, or on first entry for `lazy: true`,
      and again on every entry after a drop for `retain: false`.
      Default: `{:ok, screen}`. Side effects in `c:mount/2` (a database
      read, a subscription) therefore run once per entry for a
      `retain: false` screen.
    * `c:handle_event/3` - runs in `dispatch_event/3`. No default. Returns
      `{:noreply, screen}`, or asks for navigation with
      `{:push, name, screen}`, `{:switch_to, name, screen}`,
      `{:push, name, screen, assigns}`, `{:switch_to, name, screen, assigns}`,
      `{:pop, screen}` or `{:select, name, screen}`. See "Navigation
      requests" below.
    * `c:on_pre_enter/1`, `c:on_enter/1`, `c:on_pre_leave/1`,
      `c:on_leave/1` - run during a switch. Default: `{:ok, screen}`.

  The defaults can be overridden. Callbacks may change only `assigns`, and
  queue commands with `command/2` (see "Commands"): a
  returned struct with another `module`, `name`, `title`, `retain`,
  `lazy`, `mounted` or `params` is rejected.

  ## State fields

  Besides `assigns`, the struct records `retain` and `lazy` (copied from
  the options), `mounted` (whether `c:mount/2` has run since the screen
  was built or last dropped) and `params` (the params given to `new/2`,
  used for every later mount). `mounted?/1`, `ensure_mounted/1` and
  `unmount/1` read and change `mounted`; managers call them, screens do
  not.

  ## Navigation requests

  A screen asks for navigation from `c:handle_event/3` without seeing a
  socket or a manager:

      def handle_event("open", _event, screen), do: {:push, :details, screen}
      def handle_event("home", _event, screen), do: {:switch_to, :home, screen}
      def handle_event("back", _event, screen), do: {:pop, screen}

  `{:select, name, screen}` switches to the screen unless it is already
  current (`LiveViewNative.UI.ScreenManager.select/2`). `name` may be an
  atom or the string a `TabBar`, `BottomNavigationBar` or `Drawer` sends
  with `:on_select`, so a bar's value is passed on as it is and no atom is
  created (`docs/adr/R-030.md`):

      def handle_event("pick", event, screen), do: {:select, event.value, screen}

  `{:push, name, screen, assigns}` and `{:switch_to, name, screen, assigns}`
  also hand data to the screen being opened, as Kivy code sets attributes
  on the target screen before it sets `current`. `assigns` is a map or a
  keyword list with atom keys; `dispatch_event/3` returns it as a map (with
  a repeated keyword key, the last value wins). A list screen tells the
  detail screen which item was pressed:

      def handle_event("open", event, screen) do
        {:push, :note, screen, note: MyApp.Notes.get(event.widget_id)}
      end

  The manager mounts the target first if it is not mounted (`lazy: true`,
  or `retain: false` after it was left), then merges `assigns` into the
  target's assigns, then runs the enter callbacks. So `c:mount/2` sets the
  defaults and `c:on_pre_enter/1` already sees the handed-over data. See
  `docs/adr/R-019.md`.

  Handed-over data is not part of the URL. A deep link, a reload, or
  browser forward after a remount opens the target without it, so a
  target that takes assigns must render an empty state when they are
  missing.

  `name` must be an atom. `dispatch_event/3` only checks and returns the
  request; it does not switch. `LiveViewNative.UI.ScreenManager.dispatch_event/3`
  (and so `LiveViewNative.UI.ScreenHost`) stores the returned screen first
  and then pushes, switches or pops. A screen can make one request per
  event and cannot reply to the client.

  ## Commands

  A screen asks for a native service (a file dialog, a notification, a
  menu bar or a tray icon) by queuing a `LiveViewNative.UI.Command` with
  `command/2` in any callback, and keeps returning the usual shapes:

      def handle_event("import", _event, screen) do
        {:ok, open} = Command.open_file(id: "import", reply: "imported", title: "Import notes")
        {:noreply, LiveViewNative.UI.Screen.command(screen, open)}
      end

      def handle_event("imported", %Event{event: :on_result, value: {:ok, [path]}}, screen), do: ...
      def handle_event("imported", %Event{value: :cancel}, screen), do: {:noreply, screen}
      def handle_event("imported", %Event{value: {:error, _}}, screen), do: ...

  `LiveViewNative.UI.ScreenHost` runs the queued commands once the
  callback has returned, through `LiveViewNative.UI.Services`, and clears
  the queue. The result comes back to the same screen's `handle_event/3`
  under the command's `reply` name, while that screen is on the active
  chain; otherwise it is dropped. Inside one screen, commands run in the
  order they were queued. When several screens queue commands during one
  host operation (for example `on_leave/1` of one screen and `on_enter/1`
  of the next), they run in the manager's add order, depth first into
  child managers.

  Commands queued while the LiveView is not connected yet (the first,
  static render) are dropped; the connected mount runs the same callbacks
  again. A screen never reads the platform: every target runs every
  command, and a target without the service answers
  `{:error, :unsupported}`. `use LiveViewNative.UI.Screen` does not import
  `command/2`.

  ## Callback order

      new/2:            mount (not for lazy: true)
      ensure_mounted/1: mount (only when not mounted)
      switch(nil, b):   b.on_pre_enter, b.on_enter
      switch(a, b):     a.on_pre_leave, b.on_pre_enter, a.on_leave, b.on_enter
      begin_switch/2:   a.on_pre_leave, b.on_pre_enter
      finish_switch/2:  a.on_leave, b.on_enter

  Each callback gets the struct that the previous callback of the same
  screen returned, so assigns set in `on_pre_enter/1` are visible in
  `on_enter/1` and in the returned `{from, to}`.

  ## Differences from Kivy

  Kivy calls `on_pre_enter` on the new screen before `on_pre_leave` on the
  old one, and `on_enter` before `on_leave`. Here the leaving screen goes
  first in each phase. The old screen has then finished each phase before
  the new one starts, and `to.on_enter` is always the last callback.
  Callbacks run on the server before the new HTML exists, so they do not
  move focus; `LiveViewNative.UI.ScreenHost` moves focus and announces the
  title in the browser after the page is patched. Kivy code that relies on
  `on_enter` of the new screen running before `on_leave` of the old one
  behaves differently.

  Callbacks return only `{:ok, screen}`. A screen cannot cancel a switch.

  ## Errors

  Programming mistakes raise `ArgumentError`: a module that is not a
  screen, a callback that returns the wrong value (the message names the
  module, the callback and the value), a switch from a screen to itself, a
  missing `handle_event/3`, or a `render/1` result that is neither a
  `%LiveViewNative.UI.Widget{}` nor a `~LVN` template. An invalid tree is
  data, so `tree/2` returns `{:error, errors}` instead of raising.

  ## Accessibility

    * Every screen has a non-blank title, checked at compile time
      (WCAG 2.4.2). Callbacks cannot change it.
    * `tree/2` returns exactly the validated tree: it adds and removes no
      widget, prop or event. The roles, names, values and states that the
      widget definitions declare reach the renderer unchanged
      (WCAG 1.3.1, 4.1.2), and the keyboard behavior of the rendered
      elements is the renderer's (WCAG 2.1.1, 2.1.2, 2.4.3).
    * Moving focus and announcing the title when the screen changes
      belong to the host (`LiveViewNative.UI.ScreenHost`, "Focus and
      announcements"). Hotkeys and keymaps belong to the host (R-014). A
      `Button`'s `action` prop passes through `tree/2` unchanged.
    * `retain: false` throws away what the user typed when they leave the
      screen. For long forms, save a draft in `c:on_leave/1` or keep
      `retain: true`: losing input on "back" is a usability problem for
      everyone, and worse for users who type slowly or with assistive
      technology. A remounted screen renders through the same
      `c:render/1`, so its widgets have the same roles, names, values and
      states as on first mount (WCAG 4.1.2).
  """

  alias LiveViewNative.UI.{Composite, Event, Template, Widget, WidgetDef, Widgets}

  @allowed_opts [:name, :title, :retain, :lazy, :children]

  # The defaults make a hand-built struct retained, eager and mounted, as
  # before R-015 (docs/adr/R-015.md, Decision 2).
  @enforce_keys [:module, :name, :title]
  defstruct [
    :module,
    :name,
    :title,
    assigns: %{},
    retain: true,
    lazy: false,
    mounted: true,
    params: %{},
    commands: []
  ]

  @typedoc """
  A screen: its module, name, title, plain-map assigns, its `retain` and
  `lazy` options, whether it is mounted, the params it was built with, and
  the commands queued with `command/2` that the host has not run yet.
  """
  @type t :: %__MODULE__{
          module: module(),
          name: atom(),
          title: String.t(),
          assigns: map(),
          retain: boolean(),
          lazy: boolean(),
          mounted: boolean(),
          params: map(),
          commands: [LiveViewNative.UI.Command.t()]
        }

  @typedoc """
  A navigation request returned by `c:handle_event/3`: push the screen
  named by the atom, switch to it (clearing the history), or go back one
  step. The screen inside holds the assigns the handler set. The
  4-element forms also carry assigns to merge into the target screen
  before it is entered (see "Navigation requests").
  """
  @type navigation ::
          {:push, atom(), t()}
          | {:push, atom(), t(), assigns()}
          | {:switch_to, atom(), t()}
          | {:switch_to, atom(), t(), assigns()}
          | {:pop, t()}
          | {:select, atom() | String.t(), t()}

  @typedoc """
  Assigns handed to the screen being opened: a map or keyword list with
  atom keys.
  """
  @type assigns :: map() | keyword()

  @typedoc "An error returned by `tree/2`."
  @type tree_error :: Template.error() | Widget.error() | WidgetDef.error()

  @doc """
  Runs with the params given to `new/2`: in `new/2`, or on first entry
  for a `lazy: true` screen, and again on each entry after a drop for a
  `retain: false` screen.

  Must return `{:ok, screen}`. The default returns the screen unchanged.
  """
  @callback mount(params :: map(), screen :: t()) :: {:ok, t()}

  @doc """
  Returns the screen's widget tree from its assigns, as a
  `%LiveViewNative.UI.Widget{}` or a `~LVN` template.
  """
  @callback render(assigns :: map()) :: Widget.t() | Phoenix.LiveView.Rendered.t()

  @doc """
  Handles a widget event routed to the screen with `dispatch_event/3`.

  Must return `{:noreply, screen}`, or one of the navigation requests
  `{:push, name, screen}`, `{:push, name, screen, assigns}`,
  `{:switch_to, name, screen}`, `{:switch_to, name, screen, assigns}` and
  `{:pop, screen}` (see `t:navigation/0`). There is no default.
  """
  @callback handle_event(handler :: String.t(), event :: Event.t(), screen :: t()) ::
              {:noreply, t()} | navigation()

  @doc "Runs before a switch to this screen starts. The default does nothing."
  @callback on_pre_enter(screen :: t()) :: {:ok, t()}

  @doc "Runs when a switch to this screen has finished. The default does nothing."
  @callback on_enter(screen :: t()) :: {:ok, t()}

  @doc "Runs before a switch away from this screen starts. The default does nothing."
  @callback on_pre_leave(screen :: t()) :: {:ok, t()}

  @doc "Runs when a switch away from this screen has finished. The default does nothing."
  @callback on_leave(screen :: t()) :: {:ok, t()}

  @optional_callbacks mount: 2,
                      handle_event: 3,
                      on_pre_enter: 1,
                      on_enter: 1,
                      on_pre_leave: 1,
                      on_leave: 1

  @doc """
  Turns a module into a screen. See the module documentation for `opts`.

  Raises `ArgumentError` at compile time for an unknown option, for a
  missing or invalid `:name` or `:title`, for a `:retain` or `:lazy`
  that is not a literal `true` or `false`, or for a `:children` that is
  not a literal list of unique atoms.
  """
  @spec __using__(keyword()) :: Macro.t()
  defmacro __using__(opts) do
    screen = validate_opts!(opts)

    quote do
      @behaviour LiveViewNative.UI.Screen
      @lvn_ui_screen unquote(Macro.escape(screen))
      @before_compile LiveViewNative.UI.Screen

      import LiveViewNative.UI.Screen, only: [assign: 2, assign: 3, update: 3]

      @doc false
      def mount(_params, screen), do: {:ok, screen}

      @doc false
      def on_pre_enter(screen), do: {:ok, screen}

      @doc false
      def on_enter(screen), do: {:ok, screen}

      @doc false
      def on_pre_leave(screen), do: {:ok, screen}

      @doc false
      def on_leave(screen), do: {:ok, screen}

      defoverridable mount: 2, on_pre_enter: 1, on_enter: 1, on_pre_leave: 1, on_leave: 1
    end
  end

  @doc false
  @spec __before_compile__(Macro.Env.t()) :: Macro.t()
  defmacro __before_compile__(env) do
    # Only a public `def` counts: a private `defp render/1` cannot be called
    # as `module.render/1`.
    unless Module.defines?(env.module, {:render, 1}, :def) do
      raise CompileError,
        file: env.file,
        line: env.line,
        description:
          "#{inspect(env.module)} uses LiveViewNative.UI.Screen and must define render/1 " <>
            "returning a %LiveViewNative.UI.Widget{} or a ~LVN template"
    end

    quote generated: true do
      @doc false
      Kernel.def(__screen__(), do: @lvn_ui_screen)
    end
  end

  # Assigns

  @doc """
  Merges a keyword list or a map of assigns into `screen.assigns`.

  Works like `Phoenix.Component.assign/2`, but on the screen struct and
  without change tracking. Keys must be atoms. Raises `ArgumentError` for
  anything else.

      iex> screen = %LiveViewNative.UI.Screen{module: M, name: :s, title: "S"}
      iex> LiveViewNative.UI.Screen.assign(screen, count: 1, user: "ada").assigns
      %{count: 1, user: "ada"}

  """
  @spec assign(t(), keyword() | map()) :: t()
  def assign(%__MODULE__{} = screen, attrs) when is_list(attrs) or is_map(attrs) do
    unless (is_map(attrs) or Keyword.keyword?(attrs)) and
             Enum.all?(attrs, fn {key, _value} -> is_atom(key) end) do
      raise ArgumentError,
            "assign/2 expects a keyword list or a map with atom keys, got: #{inspect(attrs)}"
    end

    %{screen | assigns: Enum.into(attrs, screen.assigns)}
  end

  def assign(screen, attrs) do
    raise ArgumentError,
          "assign/2 expects a %LiveViewNative.UI.Screen{} and a keyword list or a map, got: " <>
            "#{inspect(screen)} and #{inspect(attrs)}"
  end

  @doc """
  Puts one assign into `screen.assigns`.

  Works like `Phoenix.Component.assign/3`, but on the screen struct. `key`
  must be an atom, otherwise it raises `ArgumentError`.

      iex> screen = %LiveViewNative.UI.Screen{module: M, name: :s, title: "S"}
      iex> LiveViewNative.UI.Screen.assign(screen, :count, 1).assigns
      %{count: 1}

  """
  @spec assign(t(), atom(), term()) :: t()
  def assign(%__MODULE__{} = screen, key, value) when is_atom(key) do
    %{screen | assigns: Map.put(screen.assigns, key, value)}
  end

  def assign(screen, key, _value) do
    raise ArgumentError,
          "assign/3 expects a %LiveViewNative.UI.Screen{} and an atom key, got: " <>
            "#{inspect(screen)} and #{inspect(key)}"
  end

  @doc """
  Replaces the assign `key` with `fun.(current_value)`.

  Works like `Phoenix.Component.update/3`, but on the screen struct.
  Raises `KeyError` when `key` is not assigned, and `ArgumentError` when
  `fun` is not a one-arity function.

      iex> screen = %LiveViewNative.UI.Screen{module: M, name: :s, title: "S", assigns: %{count: 1}}
      iex> LiveViewNative.UI.Screen.update(screen, :count, &(&1 + 1)).assigns
      %{count: 2}

  """
  @spec update(t(), atom(), (term() -> term())) :: t()
  def update(%__MODULE__{} = screen, key, fun) when is_atom(key) and is_function(fun, 1) do
    assign(screen, key, fun.(Map.fetch!(screen.assigns, key)))
  end

  def update(screen, key, fun) do
    raise ArgumentError,
          "update/3 expects a %LiveViewNative.UI.Screen{}, an atom key and a one-arity " <>
            "function, got: #{inspect(screen)}, #{inspect(key)} and #{inspect(fun)}"
  end

  # Commands

  @doc """
  Queues a `LiveViewNative.UI.Command` on the screen and returns the
  screen. `assigns` is not touched. See "Commands" in the module
  documentation.

      iex> {:ok, notify} = LiveViewNative.UI.Command.notify(id: "saved", title: "Saved")
      iex> screen = %LiveViewNative.UI.Screen{module: M, name: :s, title: "S"}
      iex> screen = LiveViewNative.UI.Screen.command(screen, notify)
      iex> {length(screen.commands), screen.assigns}
      {1, %{}}

  Raises `ArgumentError` when `screen` is not a screen or `command` is not
  a `%LiveViewNative.UI.Command{}`.
  """
  @spec command(t(), LiveViewNative.UI.Command.t()) :: t()
  def command(%__MODULE__{} = screen, %LiveViewNative.UI.Command{} = command) do
    %{screen | commands: screen.commands ++ [command]}
  end

  def command(screen, command) do
    raise ArgumentError,
          "command/2 expects a %LiveViewNative.UI.Screen{} and a " <>
            "%LiveViewNative.UI.Command{}, got: #{inspect(screen)} and #{inspect(command)}"
  end

  # Running the callbacks

  @doc """
  Builds the screen of `module` with empty assigns and keeps `params`.

  For a screen with `lazy: false` (the default) it runs `c:mount/2` once
  with `params` and returns `{:ok, screen}` with the assigns `c:mount/2`
  set and `mounted?/1` true. For a screen with `lazy: true` it runs no
  callback and returns `assigns: %{}` with `mounted?/1` false;
  `ensure_mounted/1` mounts it later with the same params. No lifecycle
  callback runs.

  Raises `ArgumentError` when `module` does not
  `use LiveViewNative.UI.Screen`, when `params` is not a map (also for a
  lazy screen), or when `c:mount/2` does not return `{:ok, screen}` with
  the same module, name, title, retain, lazy, mounted and params.
  """
  @spec new(module(), map()) :: {:ok, t()}
  def new(module, params \\ %{}) do
    %{name: name, title: title, retain: retain, lazy: lazy} = screen_module!(module)

    unless is_map(params) do
      raise ArgumentError, "new/2 expects params to be a map, got: #{inspect(params)}"
    end

    screen = %__MODULE__{
      module: module,
      name: name,
      title: title,
      assigns: %{},
      retain: retain,
      lazy: lazy,
      mounted: false,
      params: params
    }

    if lazy, do: {:ok, screen}, else: {:ok, ensure_mounted(screen)}
  end

  @doc """
  Returns `true` when the screen's `c:mount/2` has run since it was built
  or last dropped with `unmount/1`.

      iex> screen = %LiveViewNative.UI.Screen{module: M, name: :s, title: "S"}
      iex> LiveViewNative.UI.Screen.mounted?(screen)
      true

  Raises `ArgumentError` when `screen` is not a screen.
  """
  @spec mounted?(t()) :: boolean()
  def mounted?(%__MODULE__{mounted: mounted}), do: mounted
  def mounted?(screen), do: raise_screen!("mounted?/1", screen)

  @doc """
  Mounts the screen if it is not mounted.

  When `mounted?/1` is false, runs `c:mount/2` with the params the screen
  was built with, on the screen with `assigns: %{}`, and returns it with
  `mounted?/1` true. When the screen is already mounted, returns it
  unchanged and runs no callback.

  Raises `ArgumentError` when `screen` is not a screen, or when
  `c:mount/2` does not return `{:ok, screen}` with the same module, name,
  title, retain, lazy, mounted and params.
  """
  @spec ensure_mounted(t()) :: t()
  def ensure_mounted(%__MODULE__{mounted: true} = screen), do: screen

  def ensure_mounted(%__MODULE__{} = screen) do
    screen = %{screen | assigns: %{}}
    # `mount/2` sees `mounted: false` and must return it unchanged; the
    # flag is set only after the check (docs/adr/R-015.md, Decision 2).
    %{run(screen, :mount, [screen.params, screen]) | mounted: true}
  end

  def ensure_mounted(screen), do: raise_screen!("ensure_mounted/1", screen)

  @doc """
  Drops the screen's assigns: returns it with `assigns: %{}` and
  `mounted?/1` false. Runs no callback.

  A manager calls it on a `retain: false` screen that has just been left.
  `ensure_mounted/1` mounts it again.

      iex> screen = %LiveViewNative.UI.Screen{module: M, name: :s, title: "S", assigns: %{a: 1}}
      iex> screen = LiveViewNative.UI.Screen.unmount(screen)
      iex> {screen.assigns, LiveViewNative.UI.Screen.mounted?(screen)}
      {%{}, false}

  Raises `ArgumentError` when `screen` is not a screen.
  """
  @spec unmount(t()) :: t()
  def unmount(%__MODULE__{} = screen), do: %{screen | assigns: %{}, mounted: false}
  def unmount(screen), do: raise_screen!("unmount/1", screen)

  @doc """
  Runs the "pre" phase of a switch: `from.on_pre_leave/1`, then
  `to.on_pre_enter/1`.

  `from` is `nil` for the first screen; then only `to.on_pre_enter/1` runs.
  Returns `{from, to}` with the structs the callbacks returned. A screen
  transition (`LiveViewNative.UI.Transition`) is visual only and does not
  run between this function and `finish_switch/2`: the library calls
  `switch/2`. The two halves stay for callers that need them (see
  `docs/adr/R-016.md`).

  Raises `ArgumentError` when `to` is not a screen, `from` is neither a
  screen nor `nil`, both are the same screen (same module and name), or a
  callback returns a wrong value.
  """
  @spec begin_switch(t() | nil, t()) :: {t() | nil, t()}
  def begin_switch(from, to) do
    check_switch!(from, to)
    from = from && run(from, :on_pre_leave, [from])
    {from, run(to, :on_pre_enter, [to])}
  end

  @doc """
  Runs the "post" phase of a switch: `from.on_leave/1`, then
  `to.on_enter/1`.

  `from` is `nil` for the first screen; then only `to.on_enter/1` runs.
  Returns `{from, to}`. Raises `ArgumentError` in the same cases as
  `begin_switch/2`.
  """
  @spec finish_switch(t() | nil, t()) :: {t() | nil, t()}
  def finish_switch(from, to) do
    check_switch!(from, to)
    from = from && run(from, :on_leave, [from])
    {from, run(to, :on_enter, [to])}
  end

  @doc """
  Switches from `from` to `to` without a transition: `begin_switch/2`
  followed by `finish_switch/2`.

  The callbacks run in this order: `from.on_pre_leave/1`,
  `to.on_pre_enter/1`, `from.on_leave/1`, `to.on_enter/1`. With
  `from == nil` only the two `to` callbacks run. Returns `{from, to}`.
  Raises `ArgumentError` in the same cases as `begin_switch/2`.
  """
  @spec switch(t() | nil, t()) :: {t() | nil, t()}
  def switch(from, to) do
    {from, to} = begin_switch(from, to)
    finish_switch(from, to)
  end

  @doc """
  Calls the screen's `c:handle_event/3` with `handler` and `event`.

  Returns the new screen when the handler returns `{:noreply, screen}`.
  When it returns a navigation request (`{:push, name, screen}`,
  `{:switch_to, name, screen}`, `{:push, name, screen, assigns}`,
  `{:switch_to, name, screen, assigns}` or `{:pop, screen}`), returns that
  checked tuple with the new screen inside and, for the 4-element forms,
  the assigns as a map. No switch happens here;
  `LiveViewNative.UI.ScreenManager.dispatch_event/3` applies the request.

  Raises `ArgumentError` when `handler` is not a binary, `event` is not a
  `%LiveViewNative.UI.Event{}`, the module defines no `handle_event/3`, or
  `handle_event/3` returns anything else: another shape, a name that is
  not an atom, assigns that are not a map or keyword list with atom keys,
  or a screen with another module, name or title. The
  message names the module and the value.
  """
  @spec dispatch_event(t(), String.t(), Event.t()) :: t() | navigation()
  def dispatch_event(%__MODULE__{module: module} = screen, handler, %Event{} = event)
      when is_binary(handler) do
    # `function_exported?/3` is false for a module that is not loaded yet,
    # for example a struct built by hand before any `new/2` call.
    unless Code.ensure_loaded?(module) and function_exported?(module, :handle_event, 3) do
      raise ArgumentError,
            "#{inspect(module)} does not define handle_event/3, so it cannot handle " <>
              inspect(handler)
    end

    run(screen, :handle_event, [handler, event, screen])
  end

  def dispatch_event(screen, handler, event) do
    raise ArgumentError,
          "dispatch_event/3 expects a %LiveViewNative.UI.Screen{}, a binary handler and a " <>
            "%LiveViewNative.UI.Event{}, got: #{inspect(screen)}, #{inspect(handler)} and " <>
            inspect(event)
  end

  @doc """
  Renders the screen and returns its validated widget tree.

  Calls `c:render/1` with `screen.assigns`. A `~LVN` result goes through
  `LiveViewNative.UI.Template.to_widget/2`, and a
  `%LiveViewNative.UI.Widget{}` through
  `LiveViewNative.UI.WidgetDef.validate_tree/2`. Their result is returned
  unchanged: `{:ok, tree}` with defaults filled in, or `{:error, errors}`.

  The only option is `:widgets`, the list of widget definition modules the
  tree is checked against. The default is
  `LiveViewNative.UI.Widgets.core/0`.

  This function does not check that a renderer can show the types and does
  not apply keymap actions; both belong to the host.

  Raises `ArgumentError` for an option other than `:widgets`, for a
  `render/1` result that is neither a `%LiveViewNative.UI.Widget{}` nor a
  `~LVN` template, and (from `Template` or `WidgetDef`) for a bad
  `:widgets` list.

  When `:widgets` holds composite widgets, the validated tree is passed
  through `LiveViewNative.UI.Composite.expand/2`, so the result holds only
  the widgets they build (`docs/adr/R-036.md`). Without composites the
  result is the same as before.
  """
  @spec tree(t(), keyword()) :: {:ok, Widget.t()} | {:error, [tree_error(), ...]}
  def tree(screen, opts \\ [])

  def tree(%__MODULE__{module: module, assigns: assigns}, opts) do
    widgets = tree_opts!(opts)
    build_tree(module, module.render(assigns), widgets)
  end

  def tree(screen, _opts) do
    raise ArgumentError, "tree/2 expects a %LiveViewNative.UI.Screen{}, got: #{inspect(screen)}"
  end

  # The one rule for handed-over assigns, shared by `ScreenManager` and
  # `ScreenHost` (docs/adr/R-019.md, A1).
  @doc false
  @spec __valid_assigns__(term()) :: boolean()
  def __valid_assigns__(assigns) when is_map(assigns) do
    Enum.all?(assigns, fn {key, _value} -> is_atom(key) end)
  end

  def __valid_assigns__(assigns) when is_list(assigns), do: Keyword.keyword?(assigns)
  def __valid_assigns__(_assigns), do: false

  # Private helpers

  defp raise_screen!(fun_arity, value) do
    raise ArgumentError,
          "#{fun_arity} expects a %LiveViewNative.UI.Screen{}, got: #{inspect(value)}"
  end

  defp screen_module!(module) do
    if is_atom(module) and Code.ensure_loaded?(module) and
         function_exported?(module, :__screen__, 0) do
      module.__screen__()
    else
      raise ArgumentError,
            "#{inspect(module)} is not a screen, add " <>
              "`use LiveViewNative.UI.Screen, name: ..., title: ...` to it"
    end
  end

  defp check_switch!(from, to) do
    unless is_struct(to, __MODULE__) do
      raise ArgumentError,
            "a switch expects the screen to switch to as a %LiveViewNative.UI.Screen{}, got: " <>
              inspect(to)
    end

    unless is_nil(from) or is_struct(from, __MODULE__) do
      raise ArgumentError,
            "a switch expects the screen to switch from as a %LiveViewNative.UI.Screen{} " <>
              "or nil, got: #{inspect(from)}"
    end

    if from && from.module == to.module && from.name == to.name do
      raise ArgumentError,
            "cannot switch from screen #{inspect(to.name)} (#{inspect(to.module)}) to itself"
    end

    :ok
  end

  # Calls one callback of `screen.module` and checks what it returned.
  defp run(%__MODULE__{module: module} = screen, callback, args) do
    value = apply(module, callback, args)
    check_return!(screen, callback, length(args), value)
  end

  # `{:noreply, screen}` gives the bare screen; a navigation request gives
  # the tuple with the checked screen inside (docs/adr/R-014.md, 2A).
  defp check_return!(screen, :handle_event, arity, value) do
    case value do
      {:noreply, %__MODULE__{} = new} ->
        same_screen!(screen, :handle_event, arity, value, new)

      {:push, name, %__MODULE__{} = new} when is_atom(name) ->
        {:push, name, same_screen!(screen, :handle_event, arity, value, new)}

      {:switch_to, name, %__MODULE__{} = new} when is_atom(name) ->
        {:switch_to, name, same_screen!(screen, :handle_event, arity, value, new)}

      {:push, name, %__MODULE__{} = new, assigns} when is_atom(name) ->
        checked = same_screen!(screen, :handle_event, arity, value, new)
        {:push, name, checked, checked_assigns!(screen, arity, value, assigns)}

      {:switch_to, name, %__MODULE__{} = new, assigns} when is_atom(name) ->
        checked = same_screen!(screen, :handle_event, arity, value, new)
        {:switch_to, name, checked, checked_assigns!(screen, arity, value, assigns)}

      {:pop, %__MODULE__{} = new} ->
        {:pop, same_screen!(screen, :handle_event, arity, value, new)}

      {:select, name, %__MODULE__{} = new} when is_atom(name) or is_binary(name) ->
        {:select, name, same_screen!(screen, :handle_event, arity, value, new)}

      _ ->
        raise_return!(screen, :handle_event, arity, value)
    end
  end

  defp check_return!(screen, callback, arity, value) do
    case value do
      {:ok, %__MODULE__{} = new} -> same_screen!(screen, callback, arity, value, new)
      _ -> raise_return!(screen, callback, arity, value)
    end
  end

  # A keyword list becomes a map; the last value of a repeated key wins, as
  # with `Phoenix.Component.assign/2` (docs/adr/R-019.md, A1).
  defp checked_assigns!(screen, arity, value, assigns) do
    if __valid_assigns__(assigns),
      do: Map.new(assigns),
      else: raise_return!(screen, :handle_event, arity, value)
  end

  # Callbacks may change only `assigns` (docs/adr/R-015.md, Decision 2).
  defp same_screen!(screen, callback, arity, value, new) do
    if new.module == screen.module and new.name == screen.name and new.title == screen.title and
         new.retain == screen.retain and new.lazy == screen.lazy and
         new.mounted == screen.mounted and new.params == screen.params do
      new
    else
      raise_return!(screen, callback, arity, value)
    end
  end

  defp raise_return!(%__MODULE__{module: module}, callback, arity, value) do
    # The `{:noreply, ...}` shape stays first, so the R-012 wording is a
    # prefix of the R-014 one, and the R-014 list of shapes stays a prefix
    # of the R-019 one (the two 4-element shapes come after it).
    shape =
      if callback == :handle_event,
        do:
          "{:noreply, %LiveViewNative.UI.Screen{}}, {:push, name, %LiveViewNative.UI.Screen{}}, " <>
            "{:switch_to, name, %LiveViewNative.UI.Screen{}} or " <>
            "{:pop, %LiveViewNative.UI.Screen{}}, or " <>
            "{:push, name, %LiveViewNative.UI.Screen{}, assigns} or " <>
            "{:switch_to, name, %LiveViewNative.UI.Screen{}, assigns}, with an atom name, " <>
            "assigns as a map or keyword list with atom keys, or " <>
            "{:select, name, %LiveViewNative.UI.Screen{}} with an atom or string name, and",
        else: "{:ok, %LiveViewNative.UI.Screen{}} with"

    raise ArgumentError,
          "#{inspect(module)}.#{callback}/#{arity} must return #{shape} the same module, " <>
            "name and title, and unchanged retain, lazy, mounted and params, got: " <>
            inspect(value, limit: 10)
  end

  defp tree_opts!(opts) do
    unless is_list(opts) and Keyword.keyword?(opts) do
      raise ArgumentError, "tree/2 expects a keyword list of options, got: #{inspect(opts)}"
    end

    case Keyword.keys(opts) -- [:widgets] do
      [] ->
        Keyword.get_lazy(opts, :widgets, &Widgets.core/0)

      [key | _] ->
        raise ArgumentError,
              "tree/2 got the unknown option #{inspect(key)}, allowed options are: [:widgets]"
    end
  end

  # Composites are expanded after validation (docs/adr/R-036.md, D5).
  # Without a composite the validated tree comes back unchanged.
  defp build_tree(_module, %Phoenix.LiveView.Rendered{} = rendered, widgets) do
    with {:ok, tree} <- Template.to_widget(rendered, widgets: widgets) do
      Composite.expand(tree, widgets)
    end
  end

  defp build_tree(_module, %Widget{} = widget, widgets) do
    with {:ok, tree} <- WidgetDef.validate_tree(widget, widgets) do
      Composite.expand(tree, widgets)
    end
  end

  defp build_tree(module, other, _widgets) do
    raise ArgumentError,
          "#{inspect(module)}.render/1 must return a %LiveViewNative.UI.Widget{} or " <>
            "a ~LVN template, got: #{inspect(other)}"
  end

  # Compile-time option checks

  defp validate_opts!(opts) do
    unless is_list(opts) and Keyword.keyword?(opts) do
      raise ArgumentError,
            "use LiveViewNative.UI.Screen expects a keyword list of options, got: " <>
              Macro.to_string(opts)
    end

    case Keyword.keys(opts) -- @allowed_opts do
      [] ->
        :ok

      [key | _] ->
        raise ArgumentError,
              "use LiveViewNative.UI.Screen got the unknown option #{inspect(key)}, " <>
                "allowed options are: #{inspect(@allowed_opts)}"
    end

    name = check_name!(Keyword.get(opts, :name))

    unless Keyword.has_key?(opts, :title) do
      raise ArgumentError,
            "use LiveViewNative.UI.Screen requires :title, non-blank text that names the " <>
              "screen (WCAG 2.4.2)"
    end

    %{
      name: name,
      title: check_title!(Keyword.fetch!(opts, :title)),
      retain: check_flag!(:retain, Keyword.get(opts, :retain, true)),
      lazy: check_flag!(:lazy, Keyword.get(opts, :lazy, false)),
      children: check_children!(Keyword.get(opts, :children, []))
    }
  end

  # A literal list of unique atoms other than `nil`, `true` and `false`,
  # each naming the assign that holds a child manager (docs/adr/R-018.md,
  # Decision 1).
  defp check_children!(children) when is_list(children) do
    children
    |> Enum.reduce([], fn child, seen ->
      unless is_atom(child) and not is_nil(child) and not is_boolean(child) do
        raise ArgumentError,
              "use LiveViewNative.UI.Screen expects every item of :children to be an atom " <>
                "naming an assign, got: #{Macro.to_string(child)}"
      end

      if child in seen do
        raise ArgumentError,
              "use LiveViewNative.UI.Screen got #{inspect(child)} more than once in :children"
      end

      [child | seen]
    end)
    |> Enum.reverse()
  end

  defp check_children!(children) do
    raise ArgumentError,
          "use LiveViewNative.UI.Screen expects :children to be a literal list of atoms such " <>
            "as [:tabs], got: #{Macro.to_string(children)}"
  end

  # Only the literal atoms `true` and `false`: `nil`, `"no"`, `1` and a
  # non-literal AST such as `@x` are rejected (docs/adr/R-015.md).
  defp check_flag!(_key, value) when is_boolean(value), do: value

  defp check_flag!(key, value) do
    raise ArgumentError,
          "use LiveViewNative.UI.Screen expects #{inspect(key)} to be a literal true or " <>
            "false, got: #{Macro.to_string(value)}"
  end

  defp check_name!(nil) do
    raise ArgumentError,
          "use LiveViewNative.UI.Screen requires :name, a literal atom such as name: :login"
  end

  defp check_name!(name) when is_atom(name) and not is_boolean(name), do: name

  defp check_name!(name) do
    raise ArgumentError,
          "use LiveViewNative.UI.Screen expects :name to be a literal atom, got: " <>
            Macro.to_string(name)
  end

  # The rule of `LiveViewNative.UI.App`'s private `check_title!/1`, except
  # that `nil` is rejected too (docs/adr/R-012.md, Option 4A).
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
          "use LiveViewNative.UI.Screen expects :title to be non-blank text, because every " <>
            "screen needs a title that describes it (WCAG 2.4.2), got: #{format_title(title)}"
  end

  defp format_title(title) when is_binary(title), do: inspect(title)
  defp format_title(ast), do: Macro.to_string(ast)
end
