defmodule LiveViewNative.UI.ScreenManagerNestedTest do
  # Nested screen managers in the pure layer (docs/adr/R-018.md). The
  # fixtures are in `test/support/ui_nested_screens.ex`: the host-level
  # manager holds :home and :settings, :settings holds :tabs (:profile,
  # :security), and :security holds :flow (:overview, :password).
  use ExUnit.Case, async: true

  import Kernel, except: [tap: 2]

  alias LiveViewNative.UI.{Event, Screen, ScreenManager, Widget}
  alias LiveViewNative.UI.Transition.FadeTransition
  alias LiveViewNativeTest.UI.NestedScreens

  # Helpers

  defp callbacks(acc \\ []) do
    receive do
      {:screen_callback, name, callback} -> callbacks([{name, callback} | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end

  defp new!(module, params \\ %{}) do
    {:ok, screen} = Screen.new(module, params)
    screen
  end

  # The host-level manager with :home current and `settings` (Settings or
  # SettingsForget), with all callback messages drained.
  defp host(settings \\ NestedScreens.Settings, opts \\ []) do
    manager =
      ScreenManager.new(opts)
      |> ScreenManager.add(new!(NestedScreens.Home))
      |> ScreenManager.add(new!(settings))

    callbacks()
    manager
  end

  defp press(id) do
    %Event{event: :on_press, widget_id: id, widget_type: "Button", value: nil}
  end

  # Sends the press of `id` to the handler bound to it.
  defp tap(manager, id) do
    {:ok, manager} = ScreenManager.dispatch_event(manager, handler(id), press(id))
    manager
  end

  defp handler(id) do
    case id do
      "open-settings" -> "open"
      "open-password" -> "open"
      "tab-" <> _ -> "tab"
      _ -> "back"
    end
  end

  defp names(manager), do: manager |> ScreenManager.active_chain() |> Enum.map(& &1.name)

  defp settings(manager), do: Map.fetch!(manager.screens, :settings)
  defp tabs(manager), do: settings(manager).assigns.tabs
  defp security(manager), do: Map.fetch!(tabs(manager).screens, :security)
  defp flow(manager), do: security(manager).assigns.flow

  # :settings → :security → :password, with messages drained.
  defp at_password(manager \\ host()) do
    manager =
      manager
      |> ScreenManager.push(:settings)
      |> tap("tab-security")
      |> tap("open-password")

    callbacks()
    manager
  end

  defp ids(%Widget{id: id, children: children}),
    do: List.wrap(id) ++ Enum.flat_map(children, &ids/1)

  defp ids(_text), do: []

  defp outer_state(manager) do
    {ScreenManager.history(manager), ScreenManager.navigations(manager),
     ScreenManager.transition(manager), ScreenManager.last_navigation(manager),
     ScreenManager.return_focus(manager), ScreenManager.current(manager).name}
  end

  defp compile(source) do
    name =
      "LiveViewNative.UI.ScreenManagerNestedTest.Compiled#{System.unique_integer([:positive])}"

    fn -> Code.compile_string(String.replace(source, "MODULE", name)) end
  end

  defp screen_source(opts) do
    """
    defmodule MODULE do
      use LiveViewNative.UI.Screen, name: :s, title: "S"#{opts}
      def render(_assigns), do: LiveViewNative.UI.Widget.new("Text", [], ["x"])
    end
    """
  end

  describe "use LiveViewNative.UI.Screen, children:" do
    test "a value that is not a literal list raises ArgumentError naming :children" do
      assert_raise ArgumentError,
                   ~r/expects :children to be a literal list of atoms such as \[:tabs\], got: :tabs/,
                   compile(screen_source(", children: :tabs"))

      assert_raise ArgumentError, ~r/:children/, compile(screen_source(", children: @keys"))
    end

    test "an item that is not an atom raises ArgumentError naming :children" do
      for item <- [~s("tabs"), "nil", "true", "1"] do
        assert_raise ArgumentError,
                     ~r/every item of :children to be an atom naming an assign, got: #{Regex.escape(item)}/,
                     compile(screen_source(", children: [#{item}]"))
      end
    end

    test "a repeated atom raises ArgumentError naming :children" do
      assert_raise ArgumentError,
                   ~r/got :tabs more than once in :children/,
                   compile(screen_source(", children: [:tabs, :tabs]"))
    end

    test "a valid list compiles and __screen__/0 reports it" do
      assert [{module, _}] = compile(screen_source(", children: [:tabs]")).()
      assert module.__screen__().children == [:tabs]

      assert [{module, _}] = compile(screen_source(", children: [:a, :b]")).()
      assert module.__screen__().children == [:a, :b]
    end

    test "screens without the option report []" do
      assert [{module, _}] = compile(screen_source("")).()
      assert module.__screen__().children == []
      assert NestedScreens.Home.__screen__().children == []
      assert NestedScreens.Settings.__screen__().children == [:tabs]
      assert NestedScreens.Security.__screen__().children == [:flow]
    end
  end

  describe "active_chain/1" do
    test "is [] for a manager with no current screen" do
      assert ScreenManager.active_chain(ScreenManager.new()) == []

      manual = ScreenManager.new(start: :manual) |> ScreenManager.add(new!(NestedScreens.Home))
      assert ScreenManager.active_chain(manual) == []
    end

    test "is the current screen alone on a flat manager" do
      assert names(host()) == [:home]
    end

    test "follows two levels of nesting" do
      manager = ScreenManager.push(host(), :settings)
      assert names(manager) == [:settings, :profile]

      manager = tap(manager, "tab-security")
      assert names(manager) == [:settings, :security, :overview]

      manager = tap(manager, "open-password")
      assert names(manager) == [:settings, :security, :password]
    end

    test "raises for a children: key whose assign is missing or not a manager" do
      bad = ScreenManager.add(ScreenManager.new(), new!(NestedScreens.BadChildren))

      assert_raise ArgumentError,
                   ~r/active_chain\/1: screen :bad_children .* declares :tabs in :children, but assigns.tabs is not a %LiveViewNative.UI.ScreenManager\{\}, got: :nope/,
                   fn -> ScreenManager.active_chain(bad) end

      missing = ScreenManager.add(ScreenManager.new(), new!(NestedScreens.MissingChildren))

      assert_raise ArgumentError,
                   ~r/active_chain\/1: screen :missing_children .* declares :tabs in :children, but assigns.tabs is missing/,
                   fn -> ScreenManager.active_chain(missing) end
    end

    test "raises for a value that is not a manager" do
      assert_raise ArgumentError,
                   ~r/active_chain\/1 expects a %LiveViewNative.UI.ScreenManager\{\}/,
                   fn ->
                     ScreenManager.active_chain(:nope)
                   end
    end
  end

  describe "render/1" do
    test "composes two levels and leaves out every screen that is not shown" do
      manager = at_password()
      tree = ScreenManager.render(manager)
      assert %Widget{} = tree
      ids = ids(tree)

      for id <- ~w(settings-title tab-profile tab-security settings-back security-title
                   password-title password-back) do
        assert id in ids, "#{id} missing"
      end

      for id <-
            ~w(home-title open-settings profile-title overview-title open-password overview-back) do
        refute id in ids, "#{id} must not be rendered"
      end
    end

    test "keeps the pre-order: outer controls before the embedded child tree" do
      ids = at_password() |> ScreenManager.render() |> ids()
      index = &Enum.find_index(ids, fn id -> id == &1 end)

      assert index.("settings-back") < index.("security-title")
      assert index.("security-title") < index.("password-title")
    end

    test "converts a ~LVN result against the core widgets" do
      manager = ScreenManager.add(ScreenManager.new(), new!(NestedScreens.LvnChild))
      assert %Widget{type: "Column"} = tree = ScreenManager.render(manager)
      assert ids(tree) == ["lvn-text"]
    end

    test "raises for a ~LVN result that is not a valid core tree" do
      manager = ScreenManager.add(ScreenManager.new(), new!(NestedScreens.BadLvnChild))

      assert_raise ArgumentError,
                   ~r/render\/1: .*BadLvnChild.render\/1 returned a ~LVN template that is not a valid core widget tree/,
                   fn -> ScreenManager.render(manager) end
    end

    test "raises for an empty or unstarted manager" do
      assert_raise ArgumentError, ~r/render\/1 expects a manager with a current screen/, fn ->
        ScreenManager.render(ScreenManager.new())
      end

      manual = ScreenManager.new(start: :manual) |> ScreenManager.add(new!(NestedScreens.Home))

      assert_raise ArgumentError, ~r/render\/1 expects a manager with a current screen/, fn ->
        ScreenManager.render(manual)
      end
    end

    test "runs no callback" do
      manager = at_password()
      ScreenManager.render(manager)
      assert callbacks() == []
    end
  end

  describe "independent history" do
    test "a nested push changes only the :flow manager" do
      manager = ScreenManager.push(host(), :settings) |> tap("tab-security")
      before = outer_state(manager)

      tabs_before =
        {ScreenManager.history(tabs(manager)), ScreenManager.navigations(tabs(manager))}

      nested_before = ScreenManager.nested_navigations(manager)

      manager = tap(manager, "open-password")

      assert ScreenManager.history(flow(manager)) == [:overview]
      assert ScreenManager.current(flow(manager)).name == :password

      assert {ScreenManager.history(tabs(manager)), ScreenManager.navigations(tabs(manager))} ==
               tabs_before

      assert outer_state(manager) == before
      assert ScreenManager.nested_navigations(manager) == nested_before + 1
      assert ScreenManager.last_navigation_scope(manager) == :nested
      # The opener is gone, so the host focuses its container.
      assert ScreenManager.nested_focus(manager) == nil
    end

    test "the outer transition is unchanged by a nested navigation" do
      manager =
        host(NestedScreens.Settings, transition: FadeTransition.new(duration: 200))
        |> ScreenManager.push(:settings)

      assert %FadeTransition{} = ScreenManager.transition(manager)
      manager = manager |> tap("tab-security") |> tap("open-password")
      assert %FadeTransition{} = ScreenManager.transition(manager)
      assert ScreenManager.last_navigation(manager) == :push
      assert ScreenManager.navigations(manager) == 1
    end

    test "a pop returns focus to the opener, and a pop on the empty history does not bubble" do
      manager = at_password()
      before = outer_state(manager)
      tabs_history = ScreenManager.history(tabs(manager))
      nested = ScreenManager.nested_navigations(manager)

      manager = tap(manager, "password-back")

      assert ScreenManager.current(flow(manager)).name == :overview
      assert ScreenManager.history(flow(manager)) == []
      assert ScreenManager.return_focus(flow(manager)) == "open-password"
      assert ScreenManager.nested_focus(manager) == "open-password"
      assert ScreenManager.nested_navigations(manager) == nested + 1
      assert outer_state(manager) == before

      assert {:ok, manager} =
               ScreenManager.dispatch_event(manager, "back", press("overview-back"))

      overview = ScreenManager.current(flow(manager))
      assert overview.name == :overview
      assert overview.assigns.backs == 1
      assert ScreenManager.history(flow(manager)) == []
      assert ScreenManager.history(tabs(manager)) == tabs_history
      assert outer_state(manager) == before
      assert ScreenManager.nested_navigations(manager) == nested + 1
    end

    test "a tab switch by the parent counts once and keeps focus on the tab button" do
      manager = ScreenManager.push(host(), :settings)
      callbacks()
      before = outer_state(manager)

      manager = tap(manager, "tab-security")

      assert ScreenManager.current(tabs(manager)).name == :security
      assert ScreenManager.nested_navigations(manager) == 1
      assert ScreenManager.last_navigation_scope(manager) == :nested
      assert ScreenManager.nested_focus(manager) == "tab-security"
      assert outer_state(manager) == before

      assert callbacks() == [
               {:profile, :on_pre_leave},
               {:security, :on_pre_enter},
               {:profile, :on_leave},
               {:security, :on_enter}
             ]
    end

    test "an event that does not navigate changes no counter" do
      manager = ScreenManager.push(host(), :settings) |> tap("tab-security")
      nested = ScreenManager.nested_navigations(manager)

      # The current tab again: the handler does not switch.
      manager = tap(manager, "tab-security")
      assert ScreenManager.nested_navigations(manager) == nested
    end
  end

  describe "ownership" do
    test "an event on the parent's own widget reaches the parent, not the child" do
      manager = at_password()
      flow_before = flow(manager)

      manager = tap(manager, "settings-back")

      assert ScreenManager.current(manager).name == :home
      assert ScreenManager.last_navigation(manager) == :pop
      assert ScreenManager.last_navigation_scope(manager) == :self
      # The child flow was not popped.
      assert flow(manager) == flow_before
    end

    test "two screens in the chain with the same id raise" do
      manager = ScreenManager.add(ScreenManager.new(), new!(NestedScreens.DupA))

      assert_raise ArgumentError,
                   ~r/dispatch_event\/3: widget id "dup" is rendered by both :dup_a and :dup_b in the active chain/,
                   fn -> ScreenManager.dispatch_event(manager, "noop", press("dup")) end
    end

    test "a bad children: key raises from dispatch_event/3 naming the screen and the key" do
      bad = ScreenManager.add(ScreenManager.new(), new!(NestedScreens.BadChildren))

      assert_raise ArgumentError,
                   ~r/dispatch_event\/3: screen :bad_children .* declares :tabs in :children/,
                   fn -> ScreenManager.dispatch_event(bad, "x", press("bad")) end

      missing = ScreenManager.add(ScreenManager.new(), new!(NestedScreens.MissingChildren))

      assert_raise ArgumentError,
                   ~r/dispatch_event\/3: screen :missing_children .* declares :tabs in :children, but assigns.tabs is missing/,
                   fn -> ScreenManager.dispatch_event(missing, "x", press("missing")) end
    end
  end

  describe "retain:" do
    test "leaving a retained parent keeps its child managers unchanged" do
      manager = at_password()
      tabs_before = tabs(manager)
      flow_before = flow(manager)

      {:ok, manager} = ScreenManager.pop(manager)
      assert ScreenManager.current(manager).name == :home
      assert tabs(manager) == tabs_before
      assert flow(manager) == flow_before

      manager = ScreenManager.push(manager, :settings)
      assert names(manager) == [:settings, :security, :password]
      assert ScreenManager.history(flow(manager)) == [:overview]
    end

    test "re-entering a retain: false parent builds child managers with empty histories" do
      manager = at_password(host(NestedScreens.SettingsForget))
      assert ScreenManager.history(flow(manager)) == [:overview]

      {:ok, manager} = ScreenManager.pop(manager)
      assert settings(manager).assigns == %{}

      manager = ScreenManager.push(manager, :settings)
      assert names(manager) == [:settings, :profile]
      assert ScreenManager.history(tabs(manager)) == []
      assert ScreenManager.history(flow(manager)) == []
      assert ScreenManager.current(flow(manager)).name == :overview
    end
  end

  describe "callbacks" do
    test "entering and leaving a parent runs no callback on its child screens" do
      manager = host()

      manager = ScreenManager.push(manager, :settings)
      {:ok, _manager} = ScreenManager.pop(manager)

      assert callbacks() == [
               {:home, :on_pre_leave},
               {:settings, :on_pre_enter},
               {:home, :on_leave},
               {:settings, :on_enter},
               {:settings, :on_pre_leave},
               {:home, :on_pre_enter},
               {:settings, :on_leave},
               {:home, :on_enter}
             ]
    end

    test "a child manager's first screen is entered when the parent builds it" do
      callbacks()
      new!(NestedScreens.Settings)

      assert callbacks() == [
               {:settings, :mount},
               {:profile, :mount},
               {:profile, :on_pre_enter},
               {:profile, :on_enter},
               {:security, :mount},
               {:overview, :mount},
               {:overview, :on_pre_enter},
               {:overview, :on_enter},
               {:password, :mount}
             ]
    end
  end

  describe "flat managers are unchanged" do
    test "scope and counter on a manager without children:" do
      manager = host()
      assert ScreenManager.last_navigation_scope(manager) == nil
      assert ScreenManager.nested_navigations(manager) == 0
      assert ScreenManager.nested_focus(manager) == nil

      manager = ScreenManager.push(manager, :settings)
      assert ScreenManager.last_navigation_scope(manager) == :self
      assert ScreenManager.nested_navigations(manager) == 0

      manual =
        ScreenManager.new(start: :manual)
        |> ScreenManager.add(new!(NestedScreens.Home))
        |> ScreenManager.start(:home)

      assert ScreenManager.last_navigation_scope(manual) == nil
    end

    test "a host-level navigation after a nested one resets the scope to :self" do
      manager = at_password()
      assert ScreenManager.last_navigation_scope(manager) == :nested
      nested = ScreenManager.nested_navigations(manager)

      manager = tap(manager, "settings-back")
      assert ScreenManager.last_navigation_scope(manager) == :self
      assert ScreenManager.nested_focus(manager) == nil
      assert ScreenManager.nested_navigations(manager) == nested
    end

    test "the readers reject a value that is not a manager" do
      for fun <- [:render, :nested_navigations, :last_navigation_scope, :nested_focus] do
        assert_raise ArgumentError,
                     ~r/#{fun}\/1 expects a %LiveViewNative.UI.ScreenManager\{\}/,
                     fn ->
                       apply(ScreenManager, fun, [:nope])
                     end
      end
    end
  end
end
