defmodule LiveViewNative.UI.ScreenManager do
  @moduledoc """
  Holds named screens, knows which one is current and remembers where
  "back" goes, in the style of Kivy's `ScreenManager`. See
  `docs/adr/R-013.md`.

  A manager is a plain struct. Every function is a pure call that returns
  a new manager: no process, LiveView or endpoint is involved. Screen
  transitions are described in `docs/adr/R-016.md`. The caller
  must keep the returned value. `LiveViewNative.UI.ScreenHost` keeps a
  manager in a LiveView (R-014).

  ## Usage

      alias LiveViewNative.UI.{Screen, ScreenManager}

      {:ok, login} = Screen.new(MyApp.Screens.Login)
      {:ok, list} = Screen.new(MyApp.Screens.List)

      manager =
        ScreenManager.new()
        |> ScreenManager.add(login)
        |> ScreenManager.add(list)

      ScreenManager.current(manager).name
      #=> :login

      manager = ScreenManager.push(manager, :list)
      ScreenManager.history(manager)
      #=> [:login]

      {:ok, manager} = ScreenManager.pop(manager)
      ScreenManager.current(manager).name
      #=> :login

  ## Navigation

    * `switch_to/3` makes a screen current and **clears the history**. It
      is top-level navigation, like Kivy's `switch_to`.
    * `push/3` records the current screen in the history, then switches.
    * `pop/1` switches back to the newest screen in the history and
      removes it from the history. On an empty history it returns
      `{:error, :empty_history}` and changes nothing.

  `last_navigation/1` tells which of the three made the last successful
  navigation (`:push`, `:switch_to` or `:pop`), or `nil` before the first
  one. It tells a `pop/1` from a `switch_to/3` even when both end with an
  empty history (docs/adr/R-017.md).

  ### Starting at a given screen

  By default the first screen added becomes current. A manager built with
  `new(start: :manual)` only stores the screens that `add/2` gets: no
  screen is current and no callback runs until `start/2` names the screen
  to start at. `LiveViewNative.UI.ScreenHost` uses this to open the screen
  a URL names (docs/adr/R-017.md).

      manager =
        ScreenManager.new(start: :manual)
        |> ScreenManager.add(login)
        |> ScreenManager.add(list)
        |> ScreenManager.start(:list)

      ScreenManager.current(manager).name
      #=> :list
      ScreenManager.navigations(manager)
      #=> 0

  `start/2` is not a navigation: the history stays empty, `navigations/1`
  stays `0` and `transition/1` stays `nil`. Only the started screen gets
  its callbacks, so `login` above never runs `on_enter/1`, and a lazy
  screen that is not started stays unmounted. Until `start/2` is called,
  `push/3`, `switch_to/3` and `dispatch_event/3` raise `ArgumentError`, and
  `pop/1` returns `{:error, :empty_history}`.

  ### Transitions

  Every navigation has a transition, a `LiveViewNative.UI.Transition`
  struct (`NoTransition`, `FadeTransition`, `SlideTransition` or
  `SwapTransition`, each with a `duration`). It is plain data: the
  manager only records it, and `transition/1` returns the one of the last
  successful navigation (`nil` after `new/1` and `add/2`).

    * `new/1` takes `transition:`, the default of `push/3` and
      `switch_to/3`. `new/0` uses `%NoTransition{}`, so nothing moves
      unless a transition is chosen. `default_transition/1` reads it.
    * `push/3` and `switch_to/3` take `transition:` to override the
      default for one call. `push/3` records the transition with the
      history entry, and `switch_to/3` clears the recorded transitions
      together with the history.
    * `pop/2` takes `transition:`. Without it, `pop/1` and `pop/2` play
      `LiveViewNative.UI.Transition.reverse/1` of the transition recorded
      by the `push/3` of that step, so a slide to the left comes back to
      the right.
    * `dispatch_event/3` uses the default for `{:push, …}` and
      `{:switch_to, …}`, and the reversed recorded transition for
      `{:pop, …}`.

      alias LiveViewNative.UI.Transition.SlideTransition

      manager = ScreenManager.new(transition: SlideTransition.new(direction: :left))
      # … add screens …
      manager = ScreenManager.push(manager, :list)
      ScreenManager.transition(manager)
      #=> %SlideTransition{direction: :left, duration: 400}
      {:ok, manager} = ScreenManager.pop(manager)
      ScreenManager.transition(manager)
      #=> %SlideTransition{direction: :right, duration: 400}

  The transition never changes when or in which order the callbacks run
  (see "Callbacks"). `LiveViewNative.UI.ScreenHost` renders it as CSS
  classes on the Web.

  A name may appear more than once in the history (a → b → a). Each pop
  goes back exactly one step. There is one state per screen name. A
  screen with `retain: true` (the default) keeps its assigns between
  visits, including two visits in the same history. A screen with
  `retain: false` loses them after it is left and is mounted again with
  its original params on its next entry; its history entries and
  return-focus ids are kept. A screen with `lazy: true` is mounted on its
  first entry. `mounted?/2` tells whether a screen is mounted now. The
  current screen is always mounted, and a screen is never removed from
  the manager. See `docs/adr/R-015.md`.

  ## Return focus and the navigation counter

  `push/3` accepts `return_focus: id`, the id of the widget that should
  get focus when the user comes back to the current screen. It is stored
  with the history entry. After `pop/1`, `return_focus/1` returns the id
  recorded for the step just popped. After `push/3`, `switch_to/3` and
  `add/2` it returns `nil`, and `switch_to/3` clears the recorded ids
  together with the history. `dispatch_event/3` records the event's
  `widget_id` for a `{:push, name, screen}` request, so "back" returns
  focus to the widget that opened the screen.

      manager = ScreenManager.push(manager, :details, return_focus: "open")
      {:ok, manager} = ScreenManager.pop(manager)
      ScreenManager.return_focus(manager)
      #=> "open"

  `switch_to/3` does not accept `:return_focus`: it clears the history,
  so there is no step to come back to.

  `navigations/1` counts successful `push/3`, `switch_to/3` and `pop/1`
  calls. It is `0` after `new/0`, `add/2` and `start/2`.
  `last_navigation/1` returns which of the three made the last one.
  `LiveViewNative.UI.ScreenHost` renders both values so that the browser
  can move focus after a switch (docs/adr/R-063.md).

  ## Events

  `dispatch_event/3` routes a `%LiveViewNative.UI.Event{}` to the current
  screen's `handle_event/3`, stores the screen it returns, and then
  applies any navigation request the screen made:

      {:noreply, screen}           -> {:ok, manager}, same current screen
      {:push, name, screen}        -> {:ok, push(manager, name, return_focus: event.widget_id)}
      {:switch_to, name, screen}   -> {:ok, switch_to(manager, name)}
      {:pop, screen}               -> {:ok, manager} after pop/1, or
                                      {:error, :empty_history, manager}

  The screen is stored before the switch, so its `on_pre_leave/1` sees
  the assigns `handle_event/3` set. On an empty history the returned
  manager still holds those assigns.

  ## Callbacks

  Every switch goes through `LiveViewNative.UI.Screen.switch/2`, so the
  callbacks run in this order:

      add/2 (first screen only):  [to.mount], to.on_pre_enter, to.on_enter
      start/2:                    [to.mount], to.on_pre_enter, to.on_enter
      switch_to/3, push/3, pop/1: [to.mount], from.on_pre_leave, to.on_pre_enter,
                                  from.on_leave, to.on_enter, [drop from]

  `to.mount` runs only when the target is not mounted: a `lazy: true`
  screen on its first entry, or a `retain: false` screen that was left
  before (`LiveViewNative.UI.Screen.ensure_mounted/1`). It gets the params
  the screen was built with. "Drop from" happens only when the screen
  just left has `retain: false`: its assigns become `%{}`
  (`LiveViewNative.UI.Screen.unmount/1`). No callback runs for the drop,
  so `from.on_pre_leave/1` and `from.on_leave/1` still see the assigns.

  `add/2` of any later screen, and every `add/2` on a manager built with
  `new(start: :manual)`, runs no callback, so a lazy screen stays
  unmounted. The structs returned by the callbacks are stored, so assigns
  they change are kept for both the old and the new screen, unless the
  old one is dropped.

  ## Errors

  Programming mistakes raise `ArgumentError` with a message that names the
  problem: a value that is not a manager or not a screen, a duplicate
  screen name, an unknown screen name (the message lists the added
  names), a switch to the current screen, an unknown option, a
  `:return_focus` that is neither a string nor `nil`, and a non-atom name
  given to `has_screen?/2` or `mounted?/2`, and a `:transition` that is not
  a valid `LiveViewNative.UI.Transition` struct. An exception raised by a screen
  callback propagates unchanged. Because the module is pure, the manager
  the caller holds is unchanged in every error case.

  "Back" on the first screen is a normal runtime situation, so `pop/1`
  returns `{:error, :empty_history}` instead of raising.

  ## Differences from Kivy

  The callback order is `LiveViewNative.UI.Screen`'s, where the leaving
  screen goes first in each phase. Kivy's `ScreenManager` keeps no
  history; `push/3` and `pop/1` are an addition.

  Transitions are visual only. Kivy fires `on_leave` and `on_enter` after
  the animation; here all four callbacks run synchronously in `push/3`,
  `switch_to/3` and `pop/2`, before the browser starts the animation, so
  focus and the announcement of the new screen never wait for it. Only
  the entering screen animates, because the host keeps one screen in the
  page. "Back" plays the reversed transition, which Kivy does not do.

  ## Accessibility

  The manager renders nothing and handles no keyboard input. It keeps
  each screen's title unchanged, so the host can use it as the page title
  and announce it (WCAG 2.4.2, 4.1.3). It records, for each step back,
  the widget that should get focus again (`return_focus/1`), and counts
  navigations (`navigations/1`). `LiveViewNative.UI.ScreenHost` renders
  both, and its browser hook moves focus after the page is patched
  (WCAG 2.4.3). Hotkeys
  such as "back" are bound by the host (R-014); because `pop/1` does not
  raise on an empty history, such a hotkey pressed on the first screen
  cannot crash the host.

  A transition never delays a callback, the focus move or the
  announcement, adds no key handler, and is recorded as data only, so a
  key pressed during an animation is handled like any other (WCAG 2.1.1,
  2.4.3, 4.1.3).
  """

  alias LiveViewNative.UI.{Event, Screen, Transition}
  alias LiveViewNative.UI.Transition.NoTransition

  @new_opts [:transition, :start]
  @push_opts [:return_focus, :transition]
  @switch_to_opts [:transition]
  @pop_opts [:transition]

  defstruct screens: %{},
            order: [],
            current: nil,
            history: [],
            return_focus: nil,
            navigations: 0,
            default_transition: %NoTransition{},
            transition: nil,
            autostart: true,
            last_navigation: nil

  # `history` is kept newest first as `{name, return_focus, transition}`
  # entries, where `transition` is the one the push of that step played;
  # `history/1` returns the names oldest first.
  @typedoc "A screen manager. Use the functions of this module to read it."
  @opaque t :: %__MODULE__{
            screens: %{atom() => Screen.t()},
            order: [atom()],
            current: atom() | nil,
            history: [{atom(), String.t() | nil, Transition.t()}],
            return_focus: String.t() | nil,
            navigations: non_neg_integer(),
            default_transition: Transition.t(),
            transition: Transition.t() | nil,
            autostart: boolean(),
            last_navigation: :push | :switch_to | :pop | nil
          }

  @doc """
  Returns an empty manager: no screens, no current screen, no history.

      iex> manager = LiveViewNative.UI.ScreenManager.new()
      iex> LiveViewNative.UI.ScreenManager.current(manager)
      nil
      iex> LiveViewNative.UI.ScreenManager.history(manager)
      []

  Options:

    * `:transition` - the default transition of `push/3` and
      `switch_to/3`, a `LiveViewNative.UI.Transition` struct. Defaults to
      `%LiveViewNative.UI.Transition.NoTransition{}`.
    * `:start` - `:first` (the default) makes the first screen given to
      `add/2` current. `:manual` makes `add/2` only store screens; call
      `start/2` to choose the screen to start at (see "Starting at a given
      screen").

  Raises `ArgumentError` for an unknown option, for a `:transition` that
  is not a valid transition struct, and for a `:start` other than
  `:first` or `:manual`.
  """
  @spec new(keyword()) :: t()
  def new(opts \\ []) do
    check_opts!("new/1", opts, @new_opts)

    autostart =
      case Keyword.get(opts, :start, :first) do
        :first ->
          true

        :manual ->
          false

        other ->
          raise ArgumentError,
                "new/1 expects :start to be :first or :manual, got: #{inspect(other)}"
      end

    case Keyword.fetch(opts, :transition) do
      {:ok, transition} ->
        %__MODULE__{
          default_transition: check_transition!("new/1", transition),
          autostart: autostart
        }

      :error ->
        %__MODULE__{autostart: autostart}
    end
  end

  @doc """
  Adds a screen built with `LiveViewNative.UI.Screen.new/2`.

  The first screen added becomes current: it is mounted if it is not
  (a `lazy: true` screen), then its `on_pre_enter/1` and `on_enter/1`
  run. Later screens are only stored; the current screen does not change,
  no callback runs, and a lazy screen stays unmounted. On a manager built
  with `new(start: :manual)` every screen is only stored, and `start/2`
  chooses the current one.

      {:ok, login} = LiveViewNative.UI.Screen.new(MyApp.Screens.Login)
      manager = LiveViewNative.UI.ScreenManager.add(LiveViewNative.UI.ScreenManager.new(), login)

  Raises `ArgumentError` when `screen` is not a
  `%LiveViewNative.UI.Screen{}`, when its name is not an atom other than
  `nil`, `true` or `false` (possible only for a hand-built struct), or when
  a screen with the same name was already added.
  """
  @spec add(t(), Screen.t()) :: t()
  def add(%__MODULE__{} = manager, %Screen{name: name} = screen) do
    # `use LiveViewNative.UI.Screen` already rejects these names; a
    # hand-built struct could still carry one. A `nil` name would make the
    # manager look empty while it holds a screen.
    unless is_atom(name) and not is_nil(name) and not is_boolean(name) do
      raise ArgumentError,
            "add/2 expects a screen whose name is an atom other than nil, true or false, " <>
              "got: #{inspect(name)} (#{inspect(screen.module)})"
    end

    if Map.has_key?(manager.screens, name) do
      raise ArgumentError,
            "add/2 got a second screen named #{inspect(name)} (#{inspect(screen.module)}), " <>
              "screen names must be unique, added screens: #{inspect(manager.order)}"
    end

    # Adding a screen is not a navigation: the counter stays, and the
    # return focus of an earlier pop is dropped (docs/adr/R-063.md).
    manager = %{
      manager
      | order: manager.order ++ [name],
        return_focus: nil,
        transition: nil,
        last_navigation: nil
    }

    if manager.current == nil and manager.autostart do
      {nil, screen} = Screen.switch(nil, Screen.ensure_mounted(screen))
      %{manager | screens: Map.put(manager.screens, name, screen), current: name}
    else
      %{manager | screens: Map.put(manager.screens, name, screen)}
    end
  end

  def add(%__MODULE__{}, screen) do
    raise ArgumentError,
          "add/2 expects a %LiveViewNative.UI.Screen{} built with " <>
            "LiveViewNative.UI.Screen.new/2, got: #{inspect(screen)}"
  end

  def add(manager, _screen), do: raise_manager!(:add, 2, manager)

  @doc """
  Makes the screen named `name` current on a manager that has no current
  screen, such as one built with `new(start: :manual)`.

  The screen is mounted if it is not (a `lazy: true` screen), then its
  `on_pre_enter/1` and `on_enter/1` run, exactly as for the first screen
  of `add/2`. No other screen gets a callback. It is not a navigation:
  `navigations/1` stays `0`, `history/1` stays `[]`, and
  `return_focus/1`, `transition/1` and `last_navigation/1` are `nil`.

      manager =
        LiveViewNative.UI.ScreenManager.new(start: :manual)
        |> LiveViewNative.UI.ScreenManager.add(login)
        |> LiveViewNative.UI.ScreenManager.add(list)
        |> LiveViewNative.UI.ScreenManager.start(:list)

  Raises `ArgumentError` when `manager` is not a manager, when a screen is
  already current, and for an unknown screen name (the message lists the
  added screens). Errors raised by screen callbacks propagate unchanged.
  """
  @spec start(t(), atom()) :: t()
  def start(%__MODULE__{current: nil} = manager, name) do
    screen = fetch_screen!(manager, "start/2", name)
    {nil, screen} = Screen.switch(nil, Screen.ensure_mounted(screen))

    %{
      manager
      | screens: Map.put(manager.screens, screen.name, screen),
        current: screen.name,
        history: [],
        return_focus: nil,
        transition: nil,
        last_navigation: nil
    }
  end

  def start(%__MODULE__{current: current}, _name) do
    raise ArgumentError,
          "start/2 expects a manager with no current screen, " <>
            "#{inspect(current)} is already current"
  end

  def start(manager, _name), do: raise_manager!(:start, 2, manager)

  @doc """
  Makes the screen named `name` current and clears the history.

  Runs `LiveViewNative.UI.Screen.switch/2` from the current screen to the
  target and stores both returned structs.

      manager = LiveViewNative.UI.ScreenManager.switch_to(manager, :settings)

  Options:

    * `:transition` - the transition of this navigation, a
      `LiveViewNative.UI.Transition` struct. Defaults to the manager's
      default (see `new/1`). Read it afterwards with `transition/1`.

  Raises `ArgumentError` for an unknown screen name (the message lists the
  added screens), for a switch to the current screen, for an unknown
  option, for an invalid `:transition`, and on a manager built with
  `new(start: :manual)` before `start/2`. Errors raised by screen
  callbacks propagate unchanged.
  """
  @spec switch_to(t(), atom(), keyword()) :: t()
  def switch_to(manager, name, opts \\ [])

  def switch_to(%__MODULE__{} = manager, name, opts) do
    check_opts!("switch_to/3", opts, @switch_to_opts)
    transition = effective_transition!("switch_to/3", opts, manager.default_transition)
    check_started!(manager, "switch_to/3")
    target = fetch_screen!(manager, "switch_to/3", name)

    %{
      navigate(manager, target)
      | history: [],
        transition: transition,
        last_navigation: :switch_to
    }
  end

  def switch_to(manager, _name, _opts), do: raise_manager!(:switch_to, 3, manager)

  @doc """
  Records the current screen in the history, then makes the screen named
  `name` current.

  Runs `LiveViewNative.UI.Screen.switch/2` the same way as `switch_to/3`.
  `pop/1` goes back to the recorded screen.

      manager = LiveViewNative.UI.ScreenManager.push(manager, :details)
      manager = LiveViewNative.UI.ScreenManager.push(manager, :details, return_focus: "open")

  Options:

    * `:return_focus` - the id of the widget to focus when `pop/1` comes
      back to the current screen, or `nil` (the default). Read it after
      that pop with `return_focus/1`.
    * `:transition` - the transition of this navigation, a
      `LiveViewNative.UI.Transition` struct. Defaults to the manager's
      default (see `new/1`). It is recorded with the history entry, and
      `pop/1` plays its `LiveViewNative.UI.Transition.reverse/1`.

  Raises `ArgumentError` in the same cases as `switch_to/3`, and when
  `:return_focus` is neither a string nor `nil`.
  """
  @spec push(t(), atom(), keyword()) :: t()
  def push(manager, name, opts \\ [])

  def push(%__MODULE__{} = manager, name, opts) do
    check_opts!("push/3", opts, @push_opts)
    return_focus = Keyword.get(opts, :return_focus)

    unless is_nil(return_focus) or is_binary(return_focus) do
      raise ArgumentError,
            "push/3 expects :return_focus to be a string or nil, got: #{inspect(return_focus)}"
    end

    transition = effective_transition!("push/3", opts, manager.default_transition)
    check_started!(manager, "push/3")
    target = fetch_screen!(manager, "push/3", name)
    previous = manager.current
    manager = navigate(manager, target)

    %{
      manager
      | history: [{previous, return_focus, transition} | manager.history],
        transition: transition,
        last_navigation: :push
    }
  end

  def push(manager, _name, _opts), do: raise_manager!(:push, 3, manager)

  @doc """
  Goes back one step: removes the newest name from the history and
  switches to that screen.

  Returns `{:ok, manager}`, or `{:error, :empty_history}` when there is no
  history. In that case no callback runs and the manager is unchanged,
  including `transition/1`. After a successful pop, `return_focus/1`
  returns the `:return_focus` given to the `push/3` that recorded this
  step.

      iex> LiveViewNative.UI.ScreenManager.pop(LiveViewNative.UI.ScreenManager.new())
      {:error, :empty_history}

  Options:

    * `:transition` - the transition of this navigation, a
      `LiveViewNative.UI.Transition` struct. Defaults to
      `LiveViewNative.UI.Transition.reverse/1` of the transition the
      `push/3` of this step played, so "back" plays the forward motion in
      reverse.

  Options are checked before the history, so an unknown option or an
  invalid `:transition` raises `ArgumentError` even on an empty history.
  Errors raised by screen callbacks propagate unchanged.
  """
  @spec pop(t(), keyword()) :: {:ok, t()} | {:error, :empty_history}
  def pop(manager, opts \\ [])

  def pop(%__MODULE__{} = manager, opts) do
    check_opts!("pop/2", opts, @pop_opts)

    override =
      case Keyword.fetch(opts, :transition) do
        {:ok, transition} -> check_transition!("pop/2", transition)
        :error -> nil
      end

    case manager.history do
      [] ->
        {:error, :empty_history}

      [{name, return_focus, recorded} | rest] ->
        transition = override || Transition.reverse(recorded)
        target = Map.fetch!(manager.screens, name)

        {:ok,
         %{
           navigate(manager, target)
           | history: rest,
             return_focus: return_focus,
             transition: transition,
             last_navigation: :pop
         }}
    end
  end

  def pop(manager, opts), do: raise_manager!(:pop, if(opts == [], do: 1, else: 2), manager)

  @doc """
  Routes `event` to the current screen's `handle_event/3`, stores the
  screen it returns and applies its navigation request.

  Returns `{:ok, manager}`. When the screen returns `{:pop, screen}` and
  the history is empty, returns `{:error, :empty_history, manager}`, where
  `manager` holds the screen's new assigns and the current screen is
  unchanged. See "Events" in the module documentation.

      event = %LiveViewNative.UI.Event{event: :on_press, widget_id: "open", widget_type: "Button"}
      {:ok, manager} = LiveViewNative.UI.ScreenManager.dispatch_event(manager, "open", event)

  Raises `ArgumentError` when `manager` is not a manager, holds no
  screen, or was built with `new(start: :manual)` and not started, and in
  every case where `LiveViewNative.UI.Screen.dispatch_event/3`,
  `push/3` or `switch_to/3` raise (a wrong `handle_event/3` return, an
  unknown screen name, a switch to the current screen). The manager the
  caller holds is unchanged in every error case.
  """
  @spec dispatch_event(t(), String.t(), Event.t()) :: {:ok, t()} | {:error, :empty_history, t()}
  def dispatch_event(%__MODULE__{current: nil, order: []}, _handler, _event) do
    raise ArgumentError,
          "dispatch_event/3 expects a manager with at least one screen, add one with add/2 first"
  end

  def dispatch_event(%__MODULE__{current: nil}, _handler, _event) do
    raise ArgumentError, "dispatch_event/3 expects a started manager, call start/2 first"
  end

  def dispatch_event(%__MODULE__{} = manager, handler, event) do
    case Screen.dispatch_event(current(manager), handler, event) do
      %Screen{} = screen ->
        {:ok, store(manager, screen)}

      {:push, name, screen} ->
        {:ok, manager |> store(screen) |> push(name, return_focus: event.widget_id)}

      {:switch_to, name, screen} ->
        {:ok, manager |> store(screen) |> switch_to(name)}

      {:pop, screen} ->
        manager = store(manager, screen)

        case pop(manager) do
          {:ok, manager} -> {:ok, manager}
          {:error, :empty_history} -> {:error, :empty_history, manager}
        end
    end
  end

  def dispatch_event(manager, _handler, _event), do: raise_manager!(:dispatch_event, 3, manager)

  @doc """
  Returns the current screen with its latest assigns, or `nil` when no
  screen was added.

      iex> LiveViewNative.UI.ScreenManager.current(LiveViewNative.UI.ScreenManager.new())
      nil

  """
  @spec current(t()) :: Screen.t() | nil
  def current(%__MODULE__{current: nil}), do: nil
  def current(%__MODULE__{current: name, screens: screens}), do: Map.fetch!(screens, name)
  def current(manager), do: raise_manager!(:current, 1, manager)

  @doc """
  Returns `true` when a screen named `name` was added, `false` otherwise.

      iex> LiveViewNative.UI.ScreenManager.has_screen?(LiveViewNative.UI.ScreenManager.new(), :login)
      false

  Raises `ArgumentError` when `name` is not an atom.
  """
  @spec has_screen?(t(), atom()) :: boolean()
  def has_screen?(%__MODULE__{screens: screens}, name) when is_atom(name) do
    Map.has_key?(screens, name)
  end

  def has_screen?(%__MODULE__{}, name) do
    raise ArgumentError,
          "has_screen?/2 expects a screen name as an atom, got: #{inspect(name)}"
  end

  def has_screen?(manager, _name), do: raise_manager!(:has_screen?, 2, manager)

  @doc """
  Returns `true` when the screen named `name` is mounted now, `false`
  when it is not.

  A `lazy: true` screen is not mounted until its first entry, and a
  `retain: false` screen is not mounted after it was left. The current
  screen is always mounted.

      manager = LiveViewNative.UI.ScreenManager.push(manager, :details)
      LiveViewNative.UI.ScreenManager.mounted?(manager, :details)
      #=> true

  Raises `ArgumentError` when `name` is not an atom, or when no screen
  named `name` was added (the message lists the added screens).
  """
  @spec mounted?(t(), atom()) :: boolean()
  def mounted?(%__MODULE__{} = manager, name) when is_atom(name) do
    manager |> fetch_screen!("mounted?/2", name) |> Screen.mounted?()
  end

  def mounted?(%__MODULE__{}, name) do
    raise ArgumentError, "mounted?/2 expects a screen name as an atom, got: #{inspect(name)}"
  end

  def mounted?(manager, _name), do: raise_manager!(:mounted?, 2, manager)

  @doc """
  Returns the back history as a list of screen names, oldest first.

      iex> LiveViewNative.UI.ScreenManager.history(LiveViewNative.UI.ScreenManager.new())
      []

  """
  @spec history(t()) :: [atom()]
  def history(%__MODULE__{history: history}) do
    history |> Enum.reverse() |> Enum.map(&elem(&1, 0))
  end

  def history(manager), do: raise_manager!(:history, 1, manager)

  @doc """
  Returns the id of the widget to focus after the last navigation, or
  `nil`.

  It is the `:return_focus` recorded by the `push/3` whose step the last
  `pop/1` went back over. It is `nil` after `new/0`, `add/2`, `push/3` and
  `switch_to/3`, and after popping a step recorded without the option.

      iex> LiveViewNative.UI.ScreenManager.return_focus(LiveViewNative.UI.ScreenManager.new())
      nil

  """
  @spec return_focus(t()) :: String.t() | nil
  def return_focus(%__MODULE__{return_focus: return_focus}), do: return_focus
  def return_focus(manager), do: raise_manager!(:return_focus, 1, manager)

  @doc """
  Returns how many successful `push/3`, `switch_to/3` and `pop/1` calls
  the manager went through. `add/2` and a pop on an empty history do not
  count.

      iex> LiveViewNative.UI.ScreenManager.navigations(LiveViewNative.UI.ScreenManager.new())
      0

  """
  @spec navigations(t()) :: non_neg_integer()
  def navigations(%__MODULE__{navigations: navigations}), do: navigations
  def navigations(manager), do: raise_manager!(:navigations, 1, manager)

  @doc """
  Returns the transition of the last successful navigation, or `nil`.

  It is the `:transition` given to `push/3`, `switch_to/3` or `pop/2`, or
  the default that applied: the manager's default for `push/3` and
  `switch_to/3`, and the reversed transition of the step for `pop/1`. It
  is `nil` after `new/1` and `add/2`, and a pop on an empty history leaves
  it unchanged. `LiveViewNative.UI.ScreenHost` renders it as CSS classes.

      iex> LiveViewNative.UI.ScreenManager.transition(LiveViewNative.UI.ScreenManager.new())
      nil

  """
  @spec transition(t()) :: Transition.t() | nil
  def transition(%__MODULE__{transition: transition}), do: transition
  def transition(manager), do: raise_manager!(:transition, 1, manager)

  @doc """
  Returns the kind of the last successful navigation: `:push`,
  `:switch_to` or `:pop`, or `nil` when there was none.

  It is `nil` after `new/1`, `add/2` and `start/2`. `push/3`,
  `switch_to/3` and a successful `pop/2` set it, also when
  `dispatch_event/3` calls them, and a pop on an empty history leaves it
  unchanged. A pop and a `switch_to/3` from a one-step history both end
  with an empty history; this function tells them apart.
  `LiveViewNative.UI.ScreenHost` uses it to replace the browser history
  entry after a pop instead of adding one (docs/adr/R-017.md).

      iex> LiveViewNative.UI.ScreenManager.last_navigation(LiveViewNative.UI.ScreenManager.new())
      nil

  """
  @spec last_navigation(t()) :: :push | :switch_to | :pop | nil
  def last_navigation(%__MODULE__{last_navigation: kind}), do: kind
  def last_navigation(manager), do: raise_manager!(:last_navigation, 1, manager)

  @doc """
  Returns the manager's default transition, the one `push/3` and
  `switch_to/3` use when they get no `:transition` option.

      iex> LiveViewNative.UI.ScreenManager.default_transition(LiveViewNative.UI.ScreenManager.new())
      %LiveViewNative.UI.Transition.NoTransition{duration: 0}

  """
  @spec default_transition(t()) :: Transition.t()
  def default_transition(%__MODULE__{default_transition: transition}), do: transition
  def default_transition(manager), do: raise_manager!(:default_transition, 1, manager)

  # Private helpers

  # `fun_arity` is a string such as "push/3", used in the message.
  defp check_opts!(fun_arity, opts, allowed) do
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
  end

  defp effective_transition!(fun_arity, opts, default) do
    case Keyword.fetch(opts, :transition) do
      {:ok, transition} -> check_transition!(fun_arity, transition)
      :error -> default
    end
  end

  defp check_transition!(fun_arity, transition) do
    if Transition.transition?(transition) do
      transition
    else
      raise ArgumentError,
            "#{fun_arity} expects :transition to be a LiveViewNative.UI.Transition struct " <>
              "(NoTransition, FadeTransition, SlideTransition or SwapTransition) with valid " <>
              "fields, got: #{inspect(transition)}"
    end
  end

  # A manager built with `new(start: :manual)` has screens but no current
  # one until `start/2` (docs/adr/R-017.md). An empty manager keeps the
  # unknown-screen message of `fetch_screen!/3`.
  defp check_started!(%__MODULE__{current: nil, order: [_ | _]}, fun_arity) do
    raise ArgumentError, "#{fun_arity} expects a started manager, call start/2 first"
  end

  defp check_started!(_manager, _fun_arity), do: :ok

  # `fun_arity` is a string such as "push/3", used in the message.
  defp fetch_screen!(manager, fun_arity, name) do
    case manager.screens do
      %{^name => screen} ->
        screen

      _ ->
        raise ArgumentError,
              "#{fun_arity} got the unknown screen #{inspect(name)}, added screens: " <>
                inspect(manager.order)
    end
  end

  # `Screen.dispatch_event/3` has already checked that `screen` keeps the
  # current screen's module, name and title.
  defp store(manager, %Screen{name: name} = screen) do
    %{manager | screens: Map.put(manager.screens, name, screen)}
  end

  # Mounts `target` if needed, switches from the current screen to it,
  # drops the screen just left if it has `retain: false`, and stores both
  # structs (docs/adr/R-015.md, Decision 3). Counts the navigation and
  # clears the return focus. The caller sets the history and the
  # transition, and `pop/2` sets the return focus again. The transition is
  # visual only: it does not delay or reorder any callback. A switch to the current screen still raises in
  # `Screen.switch/2` before any callback: the current screen is always
  # mounted, so `ensure_mounted/1` runs nothing for it.
  defp navigate(manager, target) do
    from = Map.fetch!(manager.screens, manager.current)
    target = Screen.ensure_mounted(target)
    {from, to} = Screen.switch(from, target)
    from = if from.retain, do: from, else: Screen.unmount(from)

    screens =
      manager.screens
      |> Map.put(from.name, from)
      |> Map.put(to.name, to)

    %{
      manager
      | screens: screens,
        current: to.name,
        return_focus: nil,
        navigations: manager.navigations + 1
    }
  end

  defp raise_manager!(fun, arity, value) do
    raise ArgumentError,
          "#{fun}/#{arity} expects a %LiveViewNative.UI.ScreenManager{}, got: #{inspect(value)}"
  end
end
