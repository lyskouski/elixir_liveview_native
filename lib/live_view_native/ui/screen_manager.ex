defmodule LiveViewNative.UI.ScreenManager do
  @moduledoc """
  Holds named screens, knows which one is current and remembers where
  "back" goes, in the style of Kivy's `ScreenManager`. See
  `docs/adr/R-013.md`.

  A manager is a plain struct. Every function is a pure call that returns
  a new manager: no process, LiveView or endpoint is involved. The caller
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
  calls. It is `0` after `new/0` and `add/2`.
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
      switch_to/3, push/3, pop/1: [to.mount], from.on_pre_leave, to.on_pre_enter,
                                  from.on_leave, to.on_enter, [drop from]

  `to.mount` runs only when the target is not mounted: a `lazy: true`
  screen on its first entry, or a `retain: false` screen that was left
  before (`LiveViewNative.UI.Screen.ensure_mounted/1`). It gets the params
  the screen was built with. "Drop from" happens only when the screen
  just left has `retain: false`: its assigns become `%{}`
  (`LiveViewNative.UI.Screen.unmount/1`). No callback runs for the drop,
  so `from.on_pre_leave/1` and `from.on_leave/1` still see the assigns.

  `add/2` of any later screen runs no callback, so a lazy screen stays
  unmounted. The structs returned by the callbacks are stored, so assigns
  they change are kept for both the old and the new screen, unless the
  old one is dropped.

  ## Errors

  Programming mistakes raise `ArgumentError` with a message that names the
  problem: a value that is not a manager or not a screen, a duplicate
  screen name, an unknown screen name (the message lists the added
  names), a switch to the current screen, an unknown option, a
  `:return_focus` that is neither a string nor `nil`, and a non-atom name
  given to `has_screen?/2` or `mounted?/2`. An exception raised by a screen
  callback propagates unchanged. Because the module is pure, the manager
  the caller holds is unchanged in every error case.

  "Back" on the first screen is a normal runtime situation, so `pop/1`
  returns `{:error, :empty_history}` instead of raising.

  ## Differences from Kivy

  The callback order is `LiveViewNative.UI.Screen`'s, where the leaving
  screen goes first in each phase. Kivy's `ScreenManager` keeps no
  history; `push/3` and `pop/1` are an addition.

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
  """

  alias LiveViewNative.UI.{Event, Screen}

  @push_opts [:return_focus]
  @switch_to_opts []

  defstruct screens: %{},
            order: [],
            current: nil,
            history: [],
            return_focus: nil,
            navigations: 0

  # `history` is kept newest first as `{name, return_focus}` entries;
  # `history/1` returns the names oldest first.
  @typedoc "A screen manager. Use the functions of this module to read it."
  @opaque t :: %__MODULE__{
            screens: %{atom() => Screen.t()},
            order: [atom()],
            current: atom() | nil,
            history: [{atom(), String.t() | nil}],
            return_focus: String.t() | nil,
            navigations: non_neg_integer()
          }

  @doc """
  Returns an empty manager: no screens, no current screen, no history.

      iex> manager = LiveViewNative.UI.ScreenManager.new()
      iex> LiveViewNative.UI.ScreenManager.current(manager)
      nil
      iex> LiveViewNative.UI.ScreenManager.history(manager)
      []

  """
  @spec new() :: t()
  def new, do: %__MODULE__{}

  @doc """
  Adds a screen built with `LiveViewNative.UI.Screen.new/2`.

  The first screen added becomes current: it is mounted if it is not
  (a `lazy: true` screen), then its `on_pre_enter/1` and `on_enter/1`
  run. Later screens are only stored; the current screen does not change,
  no callback runs, and a lazy screen stays unmounted.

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
    manager = %{manager | order: manager.order ++ [name], return_focus: nil}

    if manager.current == nil do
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
  Makes the screen named `name` current and clears the history.

  Runs `LiveViewNative.UI.Screen.switch/2` from the current screen to the
  target and stores both returned structs. No options are accepted yet;
  `opts` is reserved for transitions (R-016).

      manager = LiveViewNative.UI.ScreenManager.switch_to(manager, :settings)

  Raises `ArgumentError` for an unknown screen name (the message lists the
  added screens), for a switch to the current screen and for an unknown
  option. Errors raised by screen callbacks propagate unchanged.
  """
  @spec switch_to(t(), atom(), keyword()) :: t()
  def switch_to(manager, name, opts \\ [])

  def switch_to(%__MODULE__{} = manager, name, opts) do
    check_opts!(:switch_to, opts, @switch_to_opts)
    target = fetch_screen!(manager, "switch_to/3", name)
    %{navigate(manager, target) | history: []}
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

  Raises `ArgumentError` in the same cases as `switch_to/3`, and when
  `:return_focus` is neither a string nor `nil`.
  """
  @spec push(t(), atom(), keyword()) :: t()
  def push(manager, name, opts \\ [])

  def push(%__MODULE__{} = manager, name, opts) do
    check_opts!(:push, opts, @push_opts)
    return_focus = Keyword.get(opts, :return_focus)

    unless is_nil(return_focus) or is_binary(return_focus) do
      raise ArgumentError,
            "push/3 expects :return_focus to be a string or nil, got: #{inspect(return_focus)}"
    end

    target = fetch_screen!(manager, "push/3", name)
    previous = manager.current
    manager = navigate(manager, target)
    %{manager | history: [{previous, return_focus} | manager.history]}
  end

  def push(manager, _name, _opts), do: raise_manager!(:push, 3, manager)

  @doc """
  Goes back one step: removes the newest name from the history and
  switches to that screen.

  Returns `{:ok, manager}`, or `{:error, :empty_history}` when there is no
  history. In that case no callback runs. After a successful pop,
  `return_focus/1` returns the `:return_focus` given to the `push/3` that
  recorded this step.

      iex> LiveViewNative.UI.ScreenManager.pop(LiveViewNative.UI.ScreenManager.new())
      {:error, :empty_history}

  Errors raised by screen callbacks propagate unchanged.
  """
  @spec pop(t()) :: {:ok, t()} | {:error, :empty_history}
  def pop(%__MODULE__{history: []}), do: {:error, :empty_history}

  def pop(%__MODULE__{history: [{name, return_focus} | rest]} = manager) do
    target = Map.fetch!(manager.screens, name)
    {:ok, %{navigate(manager, target) | history: rest, return_focus: return_focus}}
  end

  def pop(manager), do: raise_manager!(:pop, 1, manager)

  @doc """
  Routes `event` to the current screen's `handle_event/3`, stores the
  screen it returns and applies its navigation request.

  Returns `{:ok, manager}`. When the screen returns `{:pop, screen}` and
  the history is empty, returns `{:error, :empty_history, manager}`, where
  `manager` holds the screen's new assigns and the current screen is
  unchanged. See "Events" in the module documentation.

      event = %LiveViewNative.UI.Event{event: :on_press, widget_id: "open", widget_type: "Button"}
      {:ok, manager} = LiveViewNative.UI.ScreenManager.dispatch_event(manager, "open", event)

  Raises `ArgumentError` when `manager` is not a manager or holds no
  screen, and in every case where `LiveViewNative.UI.Screen.dispatch_event/3`,
  `push/3` or `switch_to/3` raise (a wrong `handle_event/3` return, an
  unknown screen name, a switch to the current screen). The manager the
  caller holds is unchanged in every error case.
  """
  @spec dispatch_event(t(), String.t(), Event.t()) :: {:ok, t()} | {:error, :empty_history, t()}
  def dispatch_event(%__MODULE__{current: nil}, _handler, _event) do
    raise ArgumentError,
          "dispatch_event/3 expects a manager with at least one screen, add one with add/2 first"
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

  # Private helpers

  defp check_opts!(fun, opts, allowed) do
    unless is_list(opts) and Keyword.keyword?(opts) do
      raise ArgumentError, "#{fun}/3 expects a keyword list of options, got: #{inspect(opts)}"
    end

    case Keyword.keys(opts) -- allowed do
      [] ->
        :ok

      [key | _] ->
        raise ArgumentError,
              "#{fun}/3 got the unknown option #{inspect(key)}, allowed options are: " <>
                inspect(allowed)
    end
  end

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
  # clears the return focus. The caller sets the history, and `pop/1` sets
  # the return focus again. A switch to the current screen still raises in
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
