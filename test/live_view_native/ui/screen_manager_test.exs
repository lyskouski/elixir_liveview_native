defmodule LiveViewNative.UI.ScreenManagerTest do
  # See docs/adr/R-013.md. The manager is a pure module, so every test is a
  # plain function call with no LiveView, endpoint or process.
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.{Event, Screen, ScreenManager}
  alias LiveViewNativeTest.UI.Screens

  doctest LiveViewNative.UI.ScreenManager

  # Helpers

  # Every `{:screen_callback, name, callback}` message received so far, in
  # the order they were sent.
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

  # A manager with A (current), B and C, with all messages drained.
  defp manager_abc do
    manager =
      ScreenManager.new()
      |> ScreenManager.add(new!(Screens.A))
      |> ScreenManager.add(new!(Screens.B))
      |> ScreenManager.add(new!(Screens.C))

    callbacks()
    manager
  end

  defp switch_calls(from, to) do
    [{from, :on_pre_leave}, {to, :on_pre_enter}, {from, :on_leave}, {to, :on_enter}]
  end

  defp name(manager), do: ScreenManager.current(manager).name

  # Home (current) and Details, the screens of
  # `LiveViewNativeTest.UI.ScreenHostLive` (R-014). They record their
  # callbacks in `assigns.trail` and send no messages.
  defp home_details do
    ScreenManager.new()
    |> ScreenManager.add(new!(Screens.Home))
    |> ScreenManager.add(new!(Screens.Details))
  end

  defp press(handler) do
    %Event{event: :on_press, widget_id: handler, widget_type: "Button", value: nil}
  end

  defp dispatch!(manager, handler) do
    {:ok, manager} = ScreenManager.dispatch_event(manager, handler, press(handler))
    manager
  end

  describe "new/0" do
    test "returns an empty manager" do
      manager = ScreenManager.new()

      assert ScreenManager.current(manager) == nil
      assert ScreenManager.history(manager) == []
      refute ScreenManager.has_screen?(manager, :any)
    end
  end

  describe "add/2" do
    test "makes the first screen current and runs its enter callbacks in order" do
      a = new!(Screens.A)
      assert callbacks() == [{:a, :mount}]

      manager = ScreenManager.add(ScreenManager.new(), a)

      assert name(manager) == :a
      assert callbacks() == [{:a, :on_pre_enter}, {:a, :on_enter}]
      assert ScreenManager.current(manager).assigns.trail == [:on_pre_enter, :on_enter]
      assert ScreenManager.history(manager) == []
    end

    test "a second screen leaves the current screen unchanged and runs no callback" do
      manager = ScreenManager.add(ScreenManager.new(), new!(Screens.A))
      b = new!(Screens.B)
      callbacks()
      before = ScreenManager.current(manager)

      manager = ScreenManager.add(manager, b)

      assert ScreenManager.current(manager) == before
      assert callbacks() == []
      assert ScreenManager.has_screen?(manager, :a)
      assert ScreenManager.has_screen?(manager, :b)
      assert ScreenManager.history(manager) == []
    end

    test "a later screen keeps the assigns it was built with" do
      manager = manager_abc() |> ScreenManager.push(:b)
      # Only the push ran callbacks on B; add/2 ran none.
      assert ScreenManager.current(manager).assigns.trail == [:on_pre_enter, :on_enter]
      assert ScreenManager.current(manager).assigns.params == %{}
    end

    test "raises for a duplicate name, naming the screen" do
      manager = ScreenManager.add(ScreenManager.new(), new!(Screens.A))
      a_again = new!(Screens.A)
      callbacks()

      error = assert_raise ArgumentError, fn -> ScreenManager.add(manager, a_again) end
      assert error.message =~ ":a"
      assert error.message =~ "unique"
      assert callbacks() == []
    end

    test "raises for another module with the same name" do
      manager = ScreenManager.add(ScreenManager.new(), new!(Screens.A))
      other = new!(Screens.OtherA)

      error = assert_raise ArgumentError, fn -> ScreenManager.add(manager, other) end
      assert error.message =~ ":a"
      assert error.message =~ "Screens.OtherA"
    end

    test "raises for a hand-built screen whose name is not a usable atom" do
      screen = new!(Screens.Plain)
      callbacks()

      for bad <- [nil, true, false, "plain"] do
        error =
          assert_raise ArgumentError, fn ->
            ScreenManager.add(ScreenManager.new(), %{screen | name: bad})
          end

        assert error.message =~ "add/2 expects a screen whose name is an atom"
        assert error.message =~ inspect(bad)
      end

      assert callbacks() == []
    end

    test "raises for a value that is not a %Screen{}" do
      manager = ScreenManager.new()

      for value <- [:a, %{name: :a}, Screens.A, nil] do
        error = assert_raise ArgumentError, fn -> ScreenManager.add(manager, value) end
        assert error.message =~ "%LiveViewNative.UI.Screen{}"
      end

      assert callbacks() == []
    end
  end

  describe "switch_to/3" do
    test "makes a known screen current and runs the switch callbacks in order" do
      manager = manager_abc()

      manager = ScreenManager.switch_to(manager, :b)

      assert name(manager) == :b
      assert callbacks() == switch_calls(:a, :b)
      assert ScreenManager.current(manager).assigns.trail == [:on_pre_enter, :on_enter]
      assert ScreenManager.current(manager).title == "Screen B"
    end

    test "stores the assigns the callbacks changed on the old screen" do
      manager = manager_abc() |> ScreenManager.switch_to(:b) |> ScreenManager.switch_to(:a)

      assert ScreenManager.current(manager).assigns.trail ==
               [:on_pre_enter, :on_enter, :on_pre_leave, :on_leave, :on_pre_enter, :on_enter]

      manager = ScreenManager.switch_to(manager, :b)

      assert ScreenManager.current(manager).assigns.trail ==
               [:on_pre_enter, :on_enter, :on_pre_leave, :on_leave, :on_pre_enter, :on_enter]
    end

    test "switch_to/2 works without options" do
      assert manager_abc() |> ScreenManager.switch_to(:c) |> name() == :c
    end

    test "clears the history" do
      manager =
        manager_abc()
        |> ScreenManager.push(:b)
        |> ScreenManager.push(:c)

      assert ScreenManager.history(manager) == [:a, :b]

      manager = ScreenManager.switch_to(manager, :a)

      assert ScreenManager.history(manager) == []
      assert name(manager) == :a
      callbacks()
      assert ScreenManager.pop(manager) == {:error, :empty_history}
      assert callbacks() == []
    end
  end

  describe "push/3" do
    test "records the history and runs the switch callbacks" do
      manager = manager_abc()

      manager = ScreenManager.push(manager, :b)
      assert callbacks() == switch_calls(:a, :b)
      assert ScreenManager.history(manager) == [:a]

      manager = ScreenManager.push(manager, :c, [])
      assert callbacks() == switch_calls(:b, :c)

      assert ScreenManager.history(manager) == [:a, :b]
      assert name(manager) == :c
      assert ScreenManager.current(manager).title == "Screen C"
    end
  end

  describe "pop/1" do
    test "goes back step by step, running the switch callbacks" do
      manager = manager_abc() |> ScreenManager.push(:b) |> ScreenManager.push(:c)
      callbacks()

      assert {:ok, manager} = ScreenManager.pop(manager)
      assert name(manager) == :b
      assert ScreenManager.history(manager) == [:a]
      assert callbacks() == switch_calls(:c, :b)

      assert {:ok, manager} = ScreenManager.pop(manager)
      assert name(manager) == :a
      assert ScreenManager.history(manager) == []
      assert callbacks() == switch_calls(:b, :a)

      assert ScreenManager.pop(manager) == {:error, :empty_history}
      assert callbacks() == []
    end

    test "keeps the assigns of the screen it returns to" do
      manager = manager_abc() |> ScreenManager.push(:b)
      {:ok, manager} = ScreenManager.pop(manager)

      assert ScreenManager.current(manager).assigns.trail ==
               [:on_pre_enter, :on_enter, :on_pre_leave, :on_leave, :on_pre_enter, :on_enter]
    end

    test "returns {:error, :empty_history} on an empty history and runs no callback" do
      assert ScreenManager.pop(ScreenManager.new()) == {:error, :empty_history}

      manager = ScreenManager.add(ScreenManager.new(), new!(Screens.A))
      callbacks()

      assert ScreenManager.pop(manager) == {:error, :empty_history}
      assert callbacks() == []
      assert name(manager) == :a
    end

    test "handles repeated names in the history" do
      manager = manager_abc() |> ScreenManager.push(:b) |> ScreenManager.push(:a)

      assert ScreenManager.history(manager) == [:a, :b]
      assert name(manager) == :a

      assert {:ok, manager} = ScreenManager.pop(manager)
      assert name(manager) == :b
      assert ScreenManager.history(manager) == [:a]

      assert {:ok, manager} = ScreenManager.pop(manager)
      assert name(manager) == :a
      assert ScreenManager.history(manager) == []

      assert ScreenManager.pop(manager) == {:error, :empty_history}
    end
  end

  describe "errors" do
    test "switch_to/3 and push/3 raise for an unknown name and leave the manager unchanged" do
      manager = manager_abc() |> ScreenManager.push(:b)
      callbacks()

      for fun <- [&ScreenManager.switch_to/2, &ScreenManager.push/2] do
        error = assert_raise ArgumentError, fn -> fun.(manager, :nope) end

        for name <- [":nope", ":a", ":b", ":c"] do
          assert error.message =~ name
        end
      end

      assert callbacks() == []
      assert name(manager) == :b
      assert ScreenManager.history(manager) == [:a]
    end

    test "a non-atom name raises the unknown-screen error" do
      error = assert_raise ArgumentError, fn -> ScreenManager.push(manager_abc(), "b") end
      assert error.message =~ ~s("b")
    end

    test "switch_to/3 and push/3 on an empty manager raise for every name" do
      error =
        assert_raise ArgumentError, fn -> ScreenManager.switch_to(ScreenManager.new(), :a) end

      assert error.message =~ "unknown screen :a"

      assert_raise ArgumentError, ~r/unknown screen :a/, fn ->
        ScreenManager.push(ScreenManager.new(), :a)
      end
    end

    test "switch_to/3 and push/3 to the current screen raise" do
      manager = manager_abc()

      assert_raise ArgumentError, ~r/to itself/, fn -> ScreenManager.switch_to(manager, :a) end
      assert_raise ArgumentError, ~r/to itself/, fn -> ScreenManager.push(manager, :a) end
      assert callbacks() == []
      assert ScreenManager.history(manager) == []
    end

    test "switch_to/3 and push/3 raise for an unknown option, naming it" do
      manager = manager_abc()

      assert_raise ArgumentError, ~r/switch_to\/3 got the unknown option :foo/, fn ->
        ScreenManager.switch_to(manager, :b, foo: 1)
      end

      assert_raise ArgumentError, ~r/push\/3 got the unknown option :foo/, fn ->
        ScreenManager.push(manager, :b, foo: 1)
      end

      assert_raise ArgumentError, ~r/keyword list/, fn ->
        ScreenManager.switch_to(manager, :b, :bad)
      end

      assert_raise ArgumentError, ~r/keyword list/, fn ->
        ScreenManager.push(manager, :b, [:bad])
      end

      assert callbacks() == []
    end

    test "has_screen?/2 raises for a name that is not an atom" do
      assert_raise ArgumentError, ~r/expects a screen name as an atom, got: "login"/, fn ->
        ScreenManager.has_screen?(ScreenManager.new(), "login")
      end
    end

    test "every function raises for a value that is not a manager" do
      screen = new!(Screens.Plain)

      calls = [
        {"add/2", fn -> ScreenManager.add(%{}, screen) end},
        {"switch_to/3", fn -> ScreenManager.switch_to(nil, :a) end},
        {"push/3", fn -> ScreenManager.push(:x, :a, []) end},
        {"pop/1", fn -> ScreenManager.pop(:x) end},
        {"current/1", fn -> ScreenManager.current(%{}) end},
        {"has_screen?/2", fn -> ScreenManager.has_screen?(nil, :a) end},
        {"history/1", fn -> ScreenManager.history(nil) end}
      ]

      for {fun, call} <- calls do
        error = assert_raise ArgumentError, call
        assert error.message =~ fun
        assert error.message =~ "%LiveViewNative.UI.ScreenManager{}"
      end
    end

    test "an error raised by a screen callback propagates and the manager is unchanged" do
      manager =
        ScreenManager.new()
        |> ScreenManager.add(new!(Screens.Plain))
        |> ScreenManager.add(new!(Screens.BadEnter))

      assert_raise ArgumentError, ~r/BadEnter\.on_enter\/1/, fn ->
        ScreenManager.push(manager, :bad_enter)
      end

      assert name(manager) == :plain
      assert ScreenManager.history(manager) == []
    end

    test "an error raised by the first screen's callback propagates from add/2" do
      assert_raise ArgumentError, ~r/BadEnter\.on_enter\/1/, fn ->
        ScreenManager.add(ScreenManager.new(), new!(Screens.BadEnter))
      end
    end
  end

  describe "dispatch_event/3 (R-014)" do
    test "{:noreply, screen} stores the new assigns and keeps the current screen" do
      manager = home_details() |> ScreenManager.push(:details)

      assert {:ok, manager} = ScreenManager.dispatch_event(manager, "inc", press("inc"))
      assert name(manager) == :details
      assert ScreenManager.current(manager).assigns.count == 1
      assert ScreenManager.history(manager) == [:home]

      manager = dispatch!(manager, "inc")
      assert ScreenManager.current(manager).assigns.count == 2
    end

    test "{:push, name, screen} stores the screen first, then pushes" do
      manager = dispatch!(home_details(), "open")

      assert name(manager) == :details
      assert ScreenManager.history(manager) == [:home]
      assert ScreenManager.current(manager).assigns.trail == [:on_pre_enter, :on_enter]

      # Back on :home, its trail shows that "open" was stored before the
      # leave callbacks ran.
      {:ok, manager} = ScreenManager.pop(manager)

      assert ScreenManager.current(manager).assigns.trail ==
               [
                 :on_pre_enter,
                 :on_enter,
                 :open,
                 :on_pre_leave,
                 :on_leave,
                 :on_pre_enter,
                 :on_enter
               ]
    end

    test "{:switch_to, name, screen} switches and clears the history" do
      manager = home_details() |> ScreenManager.push(:details)
      manager = dispatch!(manager, "home")

      assert name(manager) == :home
      assert ScreenManager.history(manager) == []

      manager = ScreenManager.switch_to(manager, :details)

      assert ScreenManager.current(manager).assigns.trail ==
               [
                 :on_pre_enter,
                 :on_enter,
                 :home,
                 :on_pre_leave,
                 :on_leave,
                 :on_pre_enter,
                 :on_enter
               ]
    end

    test "{:pop, screen} after a push goes back and stores the screen" do
      manager = home_details() |> dispatch!("open") |> dispatch!("inc") |> dispatch!("back")

      assert name(manager) == :home
      assert ScreenManager.history(manager) == []

      manager = ScreenManager.push(manager, :details)
      assert ScreenManager.current(manager).assigns.count == 1
      assert :back in ScreenManager.current(manager).assigns.trail
    end

    test "{:pop, screen} on an empty history returns {:error, :empty_history, manager}" do
      manager = home_details()

      assert {:error, :empty_history, after_pop} =
               ScreenManager.dispatch_event(manager, "back", press("back"))

      assert name(after_pop) == :home
      assert ScreenManager.history(after_pop) == []
      # The screen's new assigns are kept; no switch callback ran.
      assert ScreenManager.current(after_pop).assigns.trail == [:on_pre_enter, :on_enter, :back]
      # The caller's manager is unchanged (pure).
      assert ScreenManager.current(manager).assigns.trail == [:on_pre_enter, :on_enter]
    end

    test "an empty manager raises ArgumentError" do
      assert_raise ArgumentError, ~r/at least one screen, add one with add\/2 first/, fn ->
        ScreenManager.dispatch_event(ScreenManager.new(), "open", press("open"))
      end
    end

    test "a value that is not a manager raises ArgumentError" do
      assert_raise ArgumentError,
                   ~r/dispatch_event\/3 expects a %LiveViewNative\.UI\.ScreenManager\{\}, got: :nope/,
                   fn -> ScreenManager.dispatch_event(:nope, "open", press("open")) end
    end

    test "a request for an unknown screen raises and lists the added screens" do
      manager = manager_abc() |> ScreenManager.add(new!(Screens.Details))
      manager = ScreenManager.push(manager, :details)

      assert_raise ArgumentError,
                   ~r/switch_to\/3 got the unknown screen :home.*\[:a, :b, :c, :details\]/,
                   fn ->
                     ScreenManager.dispatch_event(manager, "home", press("home"))
                   end
    end

    test "a wrong handle_event/3 return raises ArgumentError naming the module and the value" do
      manager = home_details() |> ScreenManager.push(:details)

      for {handler, value} <- [
            {"bad_nav", ~s({:push, "home",)},
            {"oops", ":oops"},
            {"rename_nav", "name: :other"}
          ] do
        error =
          assert_raise ArgumentError, fn ->
            ScreenManager.dispatch_event(manager, handler, press(handler))
          end

        assert error.message =~ "LiveViewNativeTest.UI.Screens.Details.handle_event/3 must return"
        assert error.message =~ value
      end
    end
  end

  describe "accessibility" do
    test "the title of every screen is kept through navigation" do
      manager = manager_abc()
      assert ScreenManager.current(manager).title == "Screen A"

      manager = ScreenManager.push(manager, :b)
      assert ScreenManager.current(manager).title == "Screen B"

      {:ok, manager} = ScreenManager.pop(manager)
      assert ScreenManager.current(manager).title == "Screen A"
    end

    test "on_enter of the new screen is the last callback of every navigation" do
      manager = manager_abc()

      manager = ScreenManager.switch_to(manager, :b)
      assert List.last(callbacks()) == {:b, :on_enter}

      manager = ScreenManager.push(manager, :c)
      assert List.last(callbacks()) == {:c, :on_enter}

      {:ok, _manager} = ScreenManager.pop(manager)
      assert List.last(callbacks()) == {:b, :on_enter}
    end
  end

  describe "return_focus (R-063)" do
    test "a pop returns the id recorded by the push it goes back over (2.4.3)" do
      manager = manager_abc() |> ScreenManager.push(:b, return_focus: "open")
      assert ScreenManager.return_focus(manager) == nil

      {:ok, manager} = ScreenManager.pop(manager)
      assert name(manager) == :a
      assert ScreenManager.return_focus(manager) == "open"
    end

    test "a -> b -> c with x and y: two pops return y, then x (2.4.3)" do
      manager =
        manager_abc()
        |> ScreenManager.push(:b, return_focus: "x")
        |> ScreenManager.push(:c, return_focus: "y")

      {:ok, manager} = ScreenManager.pop(manager)
      assert name(manager) == :b
      assert ScreenManager.return_focus(manager) == "y"

      {:ok, manager} = ScreenManager.pop(manager)
      assert name(manager) == :a
      assert ScreenManager.return_focus(manager) == "x"
    end

    test "is nil after new/0, add/2, push/3 without the option and switch_to/3" do
      assert ScreenManager.return_focus(ScreenManager.new()) == nil

      manager = manager_abc()
      assert ScreenManager.return_focus(manager) == nil

      {:ok, popped} = manager |> ScreenManager.push(:b, return_focus: "x") |> ScreenManager.pop()
      assert ScreenManager.return_focus(popped) == "x"

      assert popped |> ScreenManager.add(new!(Screens.Home)) |> ScreenManager.return_focus() ==
               nil

      assert popped |> ScreenManager.push(:b) |> ScreenManager.return_focus() == nil
      assert popped |> ScreenManager.switch_to(:c) |> ScreenManager.return_focus() == nil

      {:ok, without} = manager |> ScreenManager.push(:b) |> ScreenManager.pop()
      assert ScreenManager.return_focus(without) == nil
    end

    test "switch_to/3 clears the recorded ids with the history" do
      manager =
        manager_abc()
        |> ScreenManager.push(:b, return_focus: "x")
        |> ScreenManager.push(:c, return_focus: "y")
        |> ScreenManager.switch_to(:a)

      assert ScreenManager.history(manager) == []
      assert ScreenManager.pop(manager) == {:error, :empty_history}
    end

    test "history/1 still returns names only" do
      manager =
        manager_abc()
        |> ScreenManager.push(:b, return_focus: "x")
        |> ScreenManager.push(:c)

      assert ScreenManager.history(manager) == [:a, :b]
    end

    test "a :return_focus that is not a string or nil raises ArgumentError naming the option" do
      manager = manager_abc()

      error =
        assert_raise ArgumentError, fn ->
          ScreenManager.push(manager, :b, return_focus: 1)
        end

      assert error.message =~ ":return_focus"
      assert error.message =~ "got: 1"

      assert ScreenManager.push(manager, :b, return_focus: nil) |> name() == :b
    end

    test "an unknown push/3 option still raises, and names the option" do
      error =
        assert_raise ArgumentError, fn ->
          ScreenManager.push(manager_abc(), :b, bogus: true)
        end

      assert error.message =~ ":bogus"
      # R-016 added :transition and R-019 :assigns to the allowed push/3 options.
      assert error.message =~ "allowed options are: [:return_focus, :transition, :assigns]"
    end

    test "switch_to/3 rejects :return_focus, because it clears the history" do
      error =
        assert_raise ArgumentError, fn ->
          ScreenManager.switch_to(manager_abc(), :b, return_focus: "a")
        end

      assert error.message =~ "switch_to/3 got the unknown option :return_focus"
    end

    test "dispatch_event/3 records the pressed widget for a push, and back returns to it" do
      manager = home_details() |> dispatch!("open")
      assert name(manager) == :details
      assert ScreenManager.return_focus(manager) == nil

      manager = dispatch!(manager, "back")
      assert name(manager) == :home
      assert ScreenManager.return_focus(manager) == "open"
    end

    test "dispatch_event/3 with a {:noreply, screen} event keeps the return focus" do
      manager = home_details() |> dispatch!("open") |> dispatch!("back")
      assert ScreenManager.return_focus(manager) == "open"

      # Home's "back" on an empty history is not a navigation either.
      {:error, :empty_history, manager} =
        ScreenManager.dispatch_event(manager, "back", press("back"))

      assert ScreenManager.return_focus(manager) == "open"

      # On :details, "inc" returns {:noreply, screen}; the push cleared the id.
      manager = manager |> dispatch!("open") |> dispatch!("inc")
      assert ScreenManager.return_focus(manager) == nil
    end

    test "return_focus/1 raises for a value that is not a manager" do
      assert_raise ArgumentError,
                   ~r/return_focus\/1 expects a %LiveViewNative\.UI\.ScreenManager\{\}/,
                   fn ->
                     ScreenManager.return_focus(%{})
                   end
    end
  end

  describe "navigations/1 (R-063)" do
    test "is 0 after new/0 and add/2" do
      assert ScreenManager.navigations(ScreenManager.new()) == 0
      assert ScreenManager.navigations(manager_abc()) == 0
    end

    test "goes up by one for each push, switch_to and successful pop" do
      manager = manager_abc() |> ScreenManager.push(:b)
      assert ScreenManager.navigations(manager) == 1

      manager = ScreenManager.switch_to(manager, :c)
      assert ScreenManager.navigations(manager) == 2

      manager = ScreenManager.push(manager, :a)
      {:ok, manager} = ScreenManager.pop(manager)
      assert ScreenManager.navigations(manager) == 4

      # A failed pop changes nothing.
      assert ScreenManager.pop(manager) == {:error, :empty_history}
      assert ScreenManager.navigations(manager) == 4

      # add/2 of a later screen is not a navigation.
      assert manager |> ScreenManager.add(new!(Screens.Home)) |> ScreenManager.navigations() == 4
    end

    test "dispatch_event/3 counts only navigations" do
      manager = home_details()

      manager = dispatch!(manager, "open")
      assert ScreenManager.navigations(manager) == 1

      manager = dispatch!(manager, "inc")
      assert ScreenManager.navigations(manager) == 1

      manager = dispatch!(manager, "back")
      assert ScreenManager.navigations(manager) == 2
      assert ScreenManager.return_focus(manager) == "open"

      # "back" on an empty history: {:error, :empty_history, m} with the
      # counter and the return focus unchanged.
      assert {:error, :empty_history, after_pop} =
               ScreenManager.dispatch_event(manager, "back", press("back"))

      assert ScreenManager.navigations(after_pop) == 2
      assert ScreenManager.return_focus(after_pop) == "open"
    end

    test "navigations/1 raises for a value that is not a manager" do
      assert_raise ArgumentError,
                   ~r/navigations\/1 expects a %LiveViewNative\.UI\.ScreenManager\{\}/,
                   fn ->
                     ScreenManager.navigations(:nope)
                   end
    end
  end

  # R-015 helpers.

  # The stored struct of a screen that is not current. `t()` is opaque and
  # has no reader for this, so the test looks inside to check the drop.
  defp stored(manager, name), do: Map.fetch!(manager.screens, name)

  defp manager_of(modules, params \\ %{}) do
    manager =
      Enum.reduce(modules, ScreenManager.new(), fn module, manager ->
        ScreenManager.add(manager, new!(module, params))
      end)

    callbacks()
    manager
  end

  defp mounts(calls, name), do: Enum.count(calls, &(&1 == {name, :mount}))

  describe "retain: (R-015)" do
    test "retain: true keeps the assigns on a -> b -> a and mounts a once" do
      manager = ScreenManager.new() |> ScreenManager.add(new!(Screens.A))
      manager = ScreenManager.add(manager, new!(Screens.B))
      manager = ScreenManager.push(manager, :b)
      left = stored(manager, :a)
      {:ok, manager} = ScreenManager.pop(manager)

      assert mounts(callbacks(), :a) == 1
      assert ScreenManager.mounted?(manager, :a)
      # The assigns it had when it was left, plus the two enter callbacks.
      assert ScreenManager.current(manager).assigns.trail ==
               left.assigns.trail ++ [:on_pre_enter, :on_enter]

      assert left.assigns.trail == [:on_pre_enter, :on_enter, :on_pre_leave, :on_leave]
    end

    test "retain: false drops the assigns after a push and mounts again on pop" do
      manager = ScreenManager.new() |> ScreenManager.add(new!(Screens.Forget, %{"p" => 1}))
      manager = ScreenManager.add(manager, new!(Screens.B))

      manager = ScreenManager.push(manager, :b)
      assert name(manager) == :b
      assert stored(manager, :forget).assigns == %{}
      refute ScreenManager.mounted?(manager, :forget)
      assert stored(manager, :forget).params == %{"p" => 1}

      {:ok, manager} = ScreenManager.pop(manager)
      assert name(manager) == :forget
      assert ScreenManager.mounted?(manager, :forget)

      assert ScreenManager.current(manager).assigns == %{
               params: %{"p" => 1},
               trail: [:on_pre_enter, :on_enter]
             }

      assert mounts(callbacks(), :forget) == 2
    end

    test "the leave callbacks see the assigns from before the drop, including handle_event/3's" do
      manager = manager_of([Screens.ForgetMarker, Screens.B])

      {:ok, manager} = ScreenManager.dispatch_event(manager, "go", press("go"))

      assert_received {:marker, :on_pre_leave, 1}
      assert_received {:marker, :on_leave, 1}
      assert name(manager) == :b
      assert stored(manager, :forget_marker).assigns == %{}
      refute ScreenManager.mounted?(manager, :forget_marker)
    end

    test "retain: false with switch_to/3 drops the screen; switching back mounts it again" do
      manager = manager_of([Screens.Forget, Screens.B])

      manager = ScreenManager.switch_to(manager, :b)
      assert callbacks() == switch_calls(:forget, :b)
      assert stored(manager, :forget).assigns == %{}
      refute ScreenManager.mounted?(manager, :forget)

      manager = ScreenManager.switch_to(manager, :forget)
      assert callbacks() == [{:forget, :mount} | switch_calls(:b, :forget)]
      assert ScreenManager.mounted?(manager, :forget)
      assert ScreenManager.current(manager).assigns.trail == [:on_pre_enter, :on_enter]
    end

    test "the current screen is never dropped, and a retained screen keeps its state" do
      manager = manager_of([Screens.Forget, Screens.B, Screens.C])

      manager = manager |> ScreenManager.push(:b) |> ScreenManager.push(:c)
      assert ScreenManager.mounted?(manager, :b)
      assert ScreenManager.mounted?(manager, :c)
      refute ScreenManager.mounted?(manager, :forget)
    end

    test "after pop to a remounted screen return_focus/1 and history/1 are kept" do
      manager = manager_of([Screens.Forget, Screens.B])

      manager = ScreenManager.push(manager, :b, return_focus: "open")
      assert ScreenManager.history(manager) == [:forget]
      {:ok, manager} = ScreenManager.pop(manager)

      assert name(manager) == :forget
      assert ScreenManager.return_focus(manager) == "open"
      assert ScreenManager.history(manager) == []
      assert ScreenManager.navigations(manager) == 2
    end

    test "a retain: false screen twice in the history is mounted again on each pop" do
      manager = manager_of([Screens.Forget, Screens.B])

      manager =
        manager
        |> ScreenManager.push(:b, return_focus: "one")
        |> ScreenManager.push(:forget)
        |> ScreenManager.push(:b, return_focus: "two")

      assert ScreenManager.history(manager) == [:forget, :b, :forget]
      {:ok, manager} = ScreenManager.pop(manager)
      assert ScreenManager.return_focus(manager) == "two"
      {:ok, manager} = ScreenManager.pop(manager)
      {:ok, manager} = ScreenManager.pop(manager)
      assert name(manager) == :forget
      assert ScreenManager.return_focus(manager) == "one"
      assert ScreenManager.history(manager) == []
      # The push to :forget and both pops back to it each mounted it again.
      assert mounts(callbacks(), :forget) == 3
    end
  end

  describe "lazy: (R-015)" do
    test "the callback order on entry to an unmounted screen" do
      manager = manager_of([Screens.A, Screens.LazyA])

      ScreenManager.push(manager, :lazy_a)

      assert callbacks() == [
               {:lazy_a, :mount},
               {:a, :on_pre_leave},
               {:lazy_a, :on_pre_enter},
               {:a, :on_leave},
               {:lazy_a, :on_enter}
             ]
    end

    test "adding a lazy screen that is not first calls no mount/2" do
      manager = ScreenManager.new() |> ScreenManager.add(new!(Screens.A))
      callbacks()
      manager = ScreenManager.add(manager, new!(Screens.LazyA))

      assert callbacks() == []
      refute ScreenManager.mounted?(manager, :lazy_a)
      assert ScreenManager.mounted?(manager, :a)
    end

    test "a lazy screen added first is mounted, then entered" do
      manager = ScreenManager.add(ScreenManager.new(), new!(Screens.LazyA, %{"x" => 1}))

      assert callbacks() == [
               {:lazy_a, :mount},
               {:lazy_a, :on_pre_enter},
               {:lazy_a, :on_enter}
             ]

      assert ScreenManager.mounted?(manager, :lazy_a)
      assert ScreenManager.current(manager).assigns.params == %{"x" => 1}
    end

    test "the first push mounts a lazy screen once; later visits do not mount again" do
      manager = manager_of([Screens.A, Screens.LazyA])

      manager = ScreenManager.push(manager, :lazy_a)
      assert mounts(callbacks(), :lazy_a) == 1

      {:ok, manager} = ScreenManager.pop(manager)
      assert ScreenManager.mounted?(manager, :lazy_a)
      manager = ScreenManager.push(manager, :lazy_a)

      assert mounts(callbacks(), :lazy_a) == 0
      assert name(manager) == :lazy_a
    end

    test "lazy: true, retain: false mounts on every entry and drops on every exit" do
      manager = manager_of([Screens.A, Screens.LazyForget])
      refute ScreenManager.mounted?(manager, :lazy_forget)

      manager =
        Enum.reduce(1..3, manager, fn _round, manager ->
          manager = ScreenManager.push(manager, :lazy_forget)
          assert mounts(callbacks(), :lazy_forget) == 1
          assert ScreenManager.mounted?(manager, :lazy_forget)

          {:ok, manager} = ScreenManager.pop(manager)
          assert mounts(callbacks(), :lazy_forget) == 0
          refute ScreenManager.mounted?(manager, :lazy_forget)
          assert stored(manager, :lazy_forget).assigns == %{}
          manager
        end)

      assert name(manager) == :a
    end

    test "a raising mount/2 of a lazy target leaves the manager unchanged" do
      manager = manager_of([Screens.A, Screens.LazyBadMount])

      assert_raise ArgumentError, ~r/LazyBadMount\.mount\/2 must return/, fn ->
        ScreenManager.push(manager, :lazy_bad_mount)
      end

      # No callback of the current screen ran before the mount failed.
      assert callbacks() == []
      assert name(manager) == :a
      assert ScreenManager.navigations(manager) == 0
      refute ScreenManager.mounted?(manager, :lazy_bad_mount)
    end
  end

  describe "mounted?/2 (R-015)" do
    test "raises for an unknown name and lists the added names" do
      manager = manager_of([Screens.A, Screens.LazyA])

      assert_raise ArgumentError,
                   ~r/mounted\?\/2 got the unknown screen :nope, added screens: \[:a, :lazy_a\]/,
                   fn -> ScreenManager.mounted?(manager, :nope) end
    end

    test "raises for a name that is not an atom" do
      manager = manager_of([Screens.A])

      assert_raise ArgumentError,
                   ~r/mounted\?\/2 expects a screen name as an atom, got: "a"/,
                   fn -> ScreenManager.mounted?(manager, "a") end
    end

    test "raises for a value that is not a manager" do
      assert_raise ArgumentError,
                   ~r/mounted\?\/2 expects a %LiveViewNative\.UI\.ScreenManager\{\}/,
                   fn -> ScreenManager.mounted?(:nope, :a) end
    end

    test "the error messages of push/3 and switch_to/3 keep their arity" do
      manager = manager_of([Screens.A])

      assert_raise ArgumentError, ~r/^push\/3 got the unknown screen :x/, fn ->
        ScreenManager.push(manager, :x)
      end

      assert_raise ArgumentError, ~r/^switch_to\/3 got the unknown screen :x/, fn ->
        ScreenManager.switch_to(manager, :x)
      end
    end
  end

  # R-016: transitions.

  alias LiveViewNative.UI.Transition.{
    FadeTransition,
    NoTransition,
    SlideTransition,
    SwapTransition
  }

  @transitions [
    %NoTransition{},
    %FadeTransition{duration: 250},
    %SlideTransition{direction: :up, duration: 300},
    %SwapTransition{duration: 5000}
  ]

  defp abc_with(opts) do
    manager =
      opts
      |> ScreenManager.new()
      |> ScreenManager.add(new!(Screens.A))
      |> ScreenManager.add(new!(Screens.B))
      |> ScreenManager.add(new!(Screens.C))

    callbacks()
    manager
  end

  describe "transition/1 and default_transition/1 (R-016)" do
    test "transition/1 is nil after new/0, new/1 and add/2" do
      assert ScreenManager.transition(ScreenManager.new()) == nil
      assert ScreenManager.transition(ScreenManager.new([])) == nil
      assert ScreenManager.transition(ScreenManager.new(transition: FadeTransition.new())) == nil
      assert ScreenManager.transition(abc_with(transition: FadeTransition.new())) == nil
    end

    test "add/2 after a navigation clears transition/1, like return_focus/1" do
      manager =
        [transition: FadeTransition.new()]
        |> ScreenManager.new()
        |> ScreenManager.add(new!(Screens.A))
        |> ScreenManager.add(new!(Screens.B))
        |> ScreenManager.push(:b)

      assert ScreenManager.transition(manager) == FadeTransition.new()
      manager = ScreenManager.add(manager, new!(Screens.C))
      assert ScreenManager.transition(manager) == nil
    end

    test "default_transition/1 is NoTransition after new/0 and the given one after new/1" do
      assert ScreenManager.default_transition(ScreenManager.new()) == %NoTransition{}

      for transition <- @transitions do
        assert ScreenManager.default_transition(ScreenManager.new(transition: transition)) ==
                 transition
      end
    end

    test "both readers raise for a value that is not a manager" do
      assert_raise ArgumentError, ~r/^transition\/1 expects a %LiveViewNative/, fn ->
        ScreenManager.transition(:nope)
      end

      assert_raise ArgumentError, ~r/^default_transition\/1 expects a %LiveViewNative/, fn ->
        ScreenManager.default_transition(:nope)
      end
    end
  end

  describe "push/3, switch_to/3 and pop/2 with transitions (R-016)" do
    test "without :transition, push/3 and switch_to/3 record the manager's default" do
      for default <- @transitions do
        manager = abc_with(transition: default)
        assert manager |> ScreenManager.push(:b) |> ScreenManager.transition() == default
        assert manager |> ScreenManager.switch_to(:c) |> ScreenManager.transition() == default
      end
    end

    test "new/0 gives NoTransition to every navigation, so nothing changes for existing apps" do
      manager = abc_with([]) |> ScreenManager.push(:b)
      assert ScreenManager.transition(manager) == %NoTransition{}
      {:ok, manager} = ScreenManager.pop(manager)
      assert ScreenManager.transition(manager) == %NoTransition{}
    end

    test "with :transition, push/3 and switch_to/3 record that transition" do
      manager = abc_with(transition: FadeTransition.new())

      for transition <- @transitions do
        assert manager
               |> ScreenManager.push(:b, transition: transition)
               |> ScreenManager.transition() == transition

        assert manager
               |> ScreenManager.switch_to(:b, transition: transition)
               |> ScreenManager.transition() == transition
      end
    end

    test "pop/1 plays the reverse of the push's transition, with the same duration" do
      manager =
        abc_with([])
        |> ScreenManager.push(:b, transition: %SlideTransition{direction: :up, duration: 250})

      {:ok, manager} = ScreenManager.pop(manager)

      assert ScreenManager.transition(manager) == %SlideTransition{
               direction: :down,
               duration: 250
             }
    end

    test "pop/2 with :transition plays that transition" do
      manager = abc_with([]) |> ScreenManager.push(:b, transition: SlideTransition.new())

      for transition <- @transitions do
        {:ok, popped} = ScreenManager.pop(manager, transition: transition)
        assert ScreenManager.transition(popped) == transition
        assert name(popped) == :a
      end
    end

    test "a -> b -> c with two transitions pops them in reverse order" do
      manager =
        abc_with([])
        |> ScreenManager.push(:b, transition: SlideTransition.new(direction: :left))
        |> ScreenManager.push(:c, transition: FadeTransition.new(duration: 100))

      {:ok, manager} = ScreenManager.pop(manager)
      assert ScreenManager.transition(manager) == FadeTransition.new(duration: 100)
      {:ok, manager} = ScreenManager.pop(manager)
      assert ScreenManager.transition(manager) == SlideTransition.new(direction: :right)
    end

    test "switch_to/3 clears the recorded transitions with the history" do
      manager =
        abc_with([])
        |> ScreenManager.push(:b, transition: SlideTransition.new())
        |> ScreenManager.switch_to(:c, transition: SwapTransition.new())

      assert ScreenManager.history(manager) == []
      assert ScreenManager.pop(manager) == {:error, :empty_history}
      assert ScreenManager.transition(manager) == SwapTransition.new()
    end

    test "a pop on an empty history leaves transition/1 unchanged" do
      manager = abc_with([]) |> ScreenManager.switch_to(:b, transition: FadeTransition.new())
      assert ScreenManager.pop(manager) == {:error, :empty_history}

      assert ScreenManager.pop(manager, transition: SwapTransition.new()) ==
               {:error, :empty_history}

      assert ScreenManager.transition(manager) == FadeTransition.new()

      fresh = abc_with([])
      assert ScreenManager.pop(fresh) == {:error, :empty_history}
      assert ScreenManager.transition(fresh) == nil
    end

    test "pop/2 checks options before the history" do
      assert_raise ArgumentError, ~r/^pop\/2 got the unknown option :bogus/, fn ->
        ScreenManager.pop(abc_with([]), bogus: 1)
      end

      assert_raise ArgumentError, ~r/^pop\/2 expects :transition/, fn ->
        ScreenManager.pop(abc_with([]), transition: :fade)
      end
    end

    test "pop/2 raises for a value that is not a manager" do
      assert_raise ArgumentError, ~r/^pop\/2 expects a %LiveViewNative/, fn ->
        ScreenManager.pop(:nope, transition: FadeTransition.new())
      end
    end
  end

  describe "invalid :transition (R-016)" do
    @bad [:fade, nil, %SlideTransition{direction: :diagonal}, %FadeTransition{duration: 9000}]

    test "new/1 raises naming :transition and the value" do
      for bad <- @bad do
        error = assert_raise ArgumentError, fn -> ScreenManager.new(transition: bad) end
        assert error.message =~ "new/1 expects :transition"
        assert error.message =~ inspect(bad)
      end

      assert_raise ArgumentError, ~r/^new\/1 got the unknown option :foo/, fn ->
        ScreenManager.new(foo: 1)
      end
    end

    test "push/3, switch_to/3 and pop/2 raise, run no callback, and leave the manager unchanged" do
      manager = abc_with([]) |> ScreenManager.push(:b, return_focus: "x")
      callbacks()

      calls = [
        {"push/3", &ScreenManager.push(manager, :c, transition: &1)},
        {"switch_to/3", &ScreenManager.switch_to(manager, :c, transition: &1)},
        {"pop/2", &ScreenManager.pop(manager, transition: &1)}
      ]

      for {fun, call} <- calls, bad <- @bad do
        error = assert_raise ArgumentError, fn -> call.(bad) end
        assert error.message =~ "#{fun} expects :transition", fun
        assert error.message =~ inspect(bad)
        assert callbacks() == []
        assert name(manager) == :b
        assert ScreenManager.history(manager) == [:a]
        assert ScreenManager.navigations(manager) == 1
        assert ScreenManager.transition(manager) == %NoTransition{}
      end
    end
  end

  describe "callbacks with transitions (R-016)" do
    test "the callback order is the same for every transition type" do
      for transition <- @transitions do
        manager = abc_with(transition: transition)

        manager = ScreenManager.push(manager, :b)
        assert callbacks() == switch_calls(:a, :b), inspect(transition)

        manager = ScreenManager.switch_to(manager, :c, transition: transition)
        assert callbacks() == switch_calls(:b, :c)

        manager = ScreenManager.push(manager, :a, transition: transition)
        assert callbacks() == switch_calls(:c, :a)

        {:ok, _manager} = ScreenManager.pop(manager)
        assert callbacks() == switch_calls(:a, :c)
      end
    end

    test "a retain: false screen is still dropped after on_leave/1 for every transition" do
      for transition <- @transitions do
        manager =
          [transition: transition]
          |> ScreenManager.new()
          |> ScreenManager.add(new!(Screens.Forget))
          |> ScreenManager.add(new!(Screens.B))

        callbacks()
        manager = ScreenManager.push(manager, :b)
        assert callbacks() == switch_calls(:forget, :b)
        assert stored(manager, :forget).assigns == %{}
        refute ScreenManager.mounted?(manager, :forget)
        assert ScreenManager.transition(manager) == transition
      end
    end
  end

  describe "dispatch_event/3 with transitions (R-016)" do
    test "{:push, ...} uses the default and the following {:pop, ...} uses its reverse" do
      slide = SlideTransition.new(direction: :left, duration: 300)

      manager =
        [transition: slide]
        |> ScreenManager.new()
        |> ScreenManager.add(new!(Screens.Home))
        |> ScreenManager.add(new!(Screens.Details))

      manager = dispatch!(manager, "open")
      assert ScreenManager.current(manager).name == :details
      assert ScreenManager.transition(manager) == slide

      manager = dispatch!(manager, "back")
      assert ScreenManager.current(manager).name == :home
      assert ScreenManager.transition(manager) == %{slide | direction: :right}
    end
  end

  # R-017: a manager that starts at a named screen (docs/adr/R-017.md).

  # A, B and C added to a `start: :manual` manager, with all messages
  # drained. No screen is current.
  defp manual_abc(first \\ Screens.A) do
    manager =
      ScreenManager.new(start: :manual)
      |> ScreenManager.add(new!(first))
      |> ScreenManager.add(new!(Screens.B))
      |> ScreenManager.add(new!(Screens.C))

    callbacks()
    manager
  end

  describe "new(start: :manual) and start/2 (R-017)" do
    test "add/2 on a manual manager makes no screen current and runs no callback" do
      manager = manual_abc()

      assert ScreenManager.current(manager) == nil
      assert callbacks() == []
      assert ScreenManager.navigations(manager) == 0
      assert ScreenManager.history(manager) == []
    end

    test "start/2 runs only the named screen's enter callbacks" do
      manager = ScreenManager.start(manual_abc(), :b)

      assert name(manager) == :b
      assert callbacks() == [{:b, :on_pre_enter}, {:b, :on_enter}]
      assert ScreenManager.current(manager).assigns.trail == [:on_pre_enter, :on_enter]
    end

    test "start/2 is not a navigation" do
      manager = ScreenManager.start(manual_abc(), :c)

      assert ScreenManager.navigations(manager) == 0
      assert ScreenManager.transition(manager) == nil
      assert ScreenManager.history(manager) == []
      assert ScreenManager.return_focus(manager) == nil
      assert ScreenManager.last_navigation(manager) == nil
    end

    test "with Home and Details, start(:details) leaves Home's trail empty" do
      manager =
        ScreenManager.new(start: :manual)
        |> ScreenManager.add(new!(Screens.Home))
        |> ScreenManager.add(new!(Screens.Details))
        |> ScreenManager.start(:details)

      assert ScreenManager.current(manager).assigns.trail == [:on_pre_enter, :on_enter]
      # Home was mounted by add/2 (it is not lazy) but got no callback.
      assert stored(manager, :home).assigns.trail == []
    end

    test "a lazy first screen stays unmounted when another screen is started" do
      manager = manual_abc(Screens.LazyA)
      assert callbacks() == []

      manager = ScreenManager.start(manager, :b)
      refute ScreenManager.mounted?(manager, :lazy_a)
      assert callbacks() == [{:b, :on_pre_enter}, {:b, :on_enter}]
    end

    test "starting a lazy screen mounts it first, then runs its enter callbacks" do
      manager = ScreenManager.start(manual_abc(Screens.LazyA), :lazy_a)

      assert ScreenManager.mounted?(manager, :lazy_a)
      assert callbacks() == [{:lazy_a, :mount}, {:lazy_a, :on_pre_enter}, {:lazy_a, :on_enter}]
    end

    test "start/2 raises for an unknown name and lists the added screens" do
      manager =
        ScreenManager.new(start: :manual)
        |> ScreenManager.add(new!(Screens.Home))
        |> ScreenManager.add(new!(Screens.Details))

      assert_raise ArgumentError,
                   ~r/start\/2 got the unknown screen :nope, added screens: \[:home, :details\]/,
                   fn -> ScreenManager.start(manager, :nope) end

      assert_raise ArgumentError, ~r/unknown screen "home"/, fn ->
        ScreenManager.start(manager, "home")
      end
    end

    test "start/2 raises when a screen is already current" do
      manager = ScreenManager.start(manual_abc(), :a)

      assert_raise ArgumentError,
                   ~r/start\/2 expects a manager with no current screen, :a is already current/,
                   fn ->
                     ScreenManager.start(manager, :b)
                   end

      assert_raise ArgumentError, ~r/:a is already current/, fn ->
        ScreenManager.start(manager_abc(), :b)
      end
    end

    test "start/2 raises for a value that is not a manager" do
      assert_raise ArgumentError, ~r/start\/2 expects a %LiveViewNative.UI.ScreenManager{}/, fn ->
        ScreenManager.start(:nope, :a)
      end
    end

    test "push/3, switch_to/3 and dispatch_event/3 raise before start/2 and run no callback" do
      manager = manual_abc()

      assert_raise ArgumentError,
                   ~r/push\/3 expects a started manager, call start\/2 first/,
                   fn ->
                     ScreenManager.push(manager, :b)
                   end

      assert_raise ArgumentError,
                   ~r/switch_to\/3 expects a started manager, call start\/2 first/,
                   fn -> ScreenManager.switch_to(manager, :b) end

      assert_raise ArgumentError, ~r/dispatch_event\/3 expects a started manager/, fn ->
        ScreenManager.dispatch_event(manager, "x", press("x"))
      end

      assert callbacks() == []
      assert ScreenManager.pop(manager) == {:error, :empty_history}
    end

    test "dispatch_event/3 on an empty manager keeps its message" do
      assert_raise ArgumentError, ~r/at least one screen/, fn ->
        ScreenManager.dispatch_event(ScreenManager.new(start: :manual), "x", press("x"))
      end
    end

    test "new/1 rejects a :start other than :first or :manual" do
      assert_raise ArgumentError,
                   ~r/new\/1 expects :start to be :first or :manual, got: :bogus/,
                   fn ->
                     ScreenManager.new(start: :bogus)
                   end
    end

    test "new(start: :first) behaves like new/0" do
      manager =
        ScreenManager.new(start: :first)
        |> ScreenManager.add(new!(Screens.A))

      assert name(manager) == :a
      assert callbacks() == [{:a, :mount}, {:a, :on_pre_enter}, {:a, :on_enter}]
    end
  end

  describe "last_navigation/1 (R-017)" do
    test "is nil after new/0 and add/2" do
      assert ScreenManager.last_navigation(ScreenManager.new()) == nil
      assert ScreenManager.last_navigation(manager_abc()) == nil
    end

    test "names push/3, pop/2 and switch_to/3" do
      manager = ScreenManager.push(manager_abc(), :b)
      assert ScreenManager.last_navigation(manager) == :push

      {:ok, manager} = ScreenManager.pop(manager)
      assert ScreenManager.last_navigation(manager) == :pop

      manager = ScreenManager.switch_to(manager, :c)
      assert ScreenManager.last_navigation(manager) == :switch_to
    end

    test "a pop on an empty history leaves it unchanged" do
      manager = ScreenManager.switch_to(manager_abc(), :b)
      assert ScreenManager.pop(manager) == {:error, :empty_history}
      assert ScreenManager.last_navigation(manager) == :switch_to
    end

    test "add/2 resets it to nil" do
      manager = manager_abc() |> ScreenManager.push(:b) |> ScreenManager.add(new!(Screens.LazyA))
      assert ScreenManager.last_navigation(manager) == nil
    end

    test "a pop and a switch_to/3 from a one-step history differ only here" do
      pushed = ScreenManager.push(manager_abc(), :b)
      {:ok, popped} = ScreenManager.pop(pushed)
      switched = ScreenManager.switch_to(pushed, :a)

      assert ScreenManager.history(popped) == []
      assert ScreenManager.history(switched) == []
      assert name(popped) == name(switched)
      assert ScreenManager.last_navigation(popped) == :pop
      assert ScreenManager.last_navigation(switched) == :switch_to
    end

    test "dispatch_event/3 sets it for all three requests" do
      manager = dispatch!(home_details(), "open")
      assert ScreenManager.last_navigation(manager) == :push

      manager = dispatch!(manager, "back")
      assert ScreenManager.last_navigation(manager) == :pop

      manager = manager |> ScreenManager.push(:details) |> dispatch!("home")
      assert ScreenManager.last_navigation(manager) == :switch_to
    end

    test "raises for a value that is not a manager" do
      assert_raise ArgumentError, ~r/last_navigation\/1 expects/, fn ->
        ScreenManager.last_navigation(:nope)
      end
    end
  end

  describe ":assigns on push/3 and switch_to/3 (R-019)" do
    # Opener (current), Recorder, LazyRecorder and ForgetRecorder, with
    # all messages drained.
    defp opener_manager do
      manager =
        ScreenManager.new()
        |> ScreenManager.add(new!(Screens.Opener))
        |> ScreenManager.add(new!(Screens.Recorder))
        |> ScreenManager.add(new!(Screens.LazyRecorder))
        |> ScreenManager.add(new!(Screens.ForgetRecorder))

      callbacks()
      manager
    end

    test "push/3 merges the assigns before the enter callbacks of the target" do
      manager = ScreenManager.push(opener_manager(), :recorder, assigns: %{item: 1})

      assert name(manager) == :recorder
      assert ScreenManager.current(manager).assigns.item == 1

      assert callbacks() == [
               {:opener, :on_pre_leave},
               {:recorder, {:on_pre_enter, 1}},
               {:opener, :on_leave},
               {:recorder, {:on_enter, 1}}
             ]
    end

    test "a lazy target is mounted first, then gets the assigns, then is entered" do
      manager = opener_manager()
      refute ScreenManager.mounted?(manager, :lazy_recorder)

      manager = ScreenManager.push(manager, :lazy_recorder, assigns: [item: 1])

      assert callbacks() == [
               {:lazy_recorder, :mount},
               {:opener, :on_pre_leave},
               {:lazy_recorder, {:on_pre_enter, 1}},
               {:opener, :on_leave},
               {:lazy_recorder, {:on_enter, 1}}
             ]

      # The handed-over value overrides the default that mount/2 set.
      assert ScreenManager.current(manager).assigns.item == 1
    end

    test "a retain: false target that was left before is mounted again, then gets the assigns" do
      manager =
        opener_manager()
        |> ScreenManager.push(:forget_recorder, assigns: %{item: 1})
        |> ScreenManager.pop()
        |> elem(1)

      refute ScreenManager.mounted?(manager, :forget_recorder)
      callbacks()

      manager = ScreenManager.push(manager, :forget_recorder, assigns: %{item: 2})

      assert callbacks() == [
               {:forget_recorder, :mount},
               {:opener, :on_pre_leave},
               {:forget_recorder, {:on_pre_enter, 2}},
               {:opener, :on_leave},
               {:forget_recorder, {:on_enter, 2}}
             ]

      assert ScreenManager.current(manager).assigns.item == 2
    end

    test "without assigns the target keeps the value mount/2 set" do
      manager = ScreenManager.push(opener_manager(), :lazy_recorder)
      assert ScreenManager.current(manager).assigns.item == :default
      assert {:lazy_recorder, {:on_pre_enter, :default}} in callbacks()
    end

    test "switch_to/3 merges the assigns the same way and clears the history" do
      manager =
        opener_manager()
        |> ScreenManager.push(:forget_recorder)
        |> ScreenManager.switch_to(:lazy_recorder, assigns: [item: 3])

      assert ScreenManager.history(manager) == []
      assert ScreenManager.last_navigation(manager) == :switch_to
      assert ScreenManager.current(manager).assigns.item == 3

      assert callbacks() |> Enum.drop_while(&(&1 != {:lazy_recorder, :mount})) == [
               {:lazy_recorder, :mount},
               {:forget_recorder, :on_pre_leave},
               {:lazy_recorder, {:on_pre_enter, 3}},
               {:forget_recorder, :on_leave},
               {:lazy_recorder, {:on_enter, 3}}
             ]
    end

    test "with a repeated keyword key the last value wins" do
      manager = ScreenManager.push(opener_manager(), :recorder, assigns: [item: 1, item: 2])
      assert ScreenManager.current(manager).assigns.item == 2
    end

    test "empty assigns change nothing" do
      plain = ScreenManager.push(opener_manager(), :recorder)
      callbacks()
      with_empty = ScreenManager.push(opener_manager(), :recorder, assigns: %{})
      callbacks()

      assert with_empty == plain
      assert ScreenManager.push(opener_manager(), :recorder, assigns: []) == plain
    end

    test "invalid assigns raise ArgumentError naming the function, before any callback" do
      manager = opener_manager()
      before = manager

      for {fun, call} <- [
            {"push/3", &ScreenManager.push(manager, :recorder, assigns: &1)},
            {"switch_to/3", &ScreenManager.switch_to(manager, :recorder, assigns: &1)}
          ],
          {bad, shown} <- [{"x", ~s("x")}, {%{"k" => 1}, ~s(%{"k" => 1})}, {[1], "[1]"}] do
        error = assert_raise ArgumentError, fn -> call.(bad) end

        assert error.message ==
                 "#{fun} expects :assigns to be a map or keyword list with atom keys, " <>
                   "got: #{shown}"
      end

      assert callbacks() == []
      assert manager == before
    end

    test "pop/2 rejects :assigns as an unknown option" do
      manager = ScreenManager.push(opener_manager(), :recorder)

      assert_raise ArgumentError,
                   "pop/2 got the unknown option :assigns, allowed options are: [:transition]",
                   fn -> ScreenManager.pop(manager, assigns: %{}) end
    end

    test "dispatch_event/3 applies {:push, name, screen, assigns} and records the opener" do
      manager = dispatch!(opener_manager(), "open")

      assert name(manager) == :recorder
      assert ScreenManager.current(manager).assigns.item == "open"
      assert ScreenManager.history(manager) == [:opener]
      assert {:recorder, {:on_pre_enter, "open"}} in callbacks()

      {:ok, manager} = ScreenManager.pop(manager)
      assert ScreenManager.return_focus(manager) == "open"
    end

    test "dispatch_event/3 applies {:switch_to, name, screen, assigns}" do
      manager = dispatch!(opener_manager(), "switch")

      assert name(manager) == :recorder
      assert ScreenManager.current(manager).assigns.item == 2
      assert ScreenManager.history(manager) == []
      assert ScreenManager.last_navigation(manager) == :switch_to
    end

    test "dispatch_event/3 with a lazy target mounts it before merging" do
      manager = dispatch!(opener_manager(), "open_lazy")
      assert ScreenManager.current(manager).assigns.item == 1
      assert [{:lazy_recorder, :mount} | _] = callbacks()
    end

    test "dispatch_event/3 with invalid assigns raises naming the module, manager unchanged" do
      manager = opener_manager()
      before = manager

      for handler <- ["bad", "bad_key", "bad_switch"] do
        assert_raise ArgumentError, ~r/Screens\.Opener\.handle_event\/3 must return/, fn ->
          ScreenManager.dispatch_event(manager, handler, press(handler))
        end
      end

      assert callbacks() == []
      assert manager == before
    end

    test "dispatch_event/3 applies the 4-element push inside a child manager" do
      manager = ScreenManager.add(ScreenManager.new(), new!(Screens.OpenerParent))
      callbacks()

      {:ok, after_open} = ScreenManager.dispatch_event(manager, "open", press("open"))

      inner = ScreenManager.current(after_open).assigns.inner
      assert ScreenManager.current(inner).name == :recorder
      assert ScreenManager.current(inner).assigns.item == "open"
      assert ScreenManager.history(inner) == [:opener]
      assert {:recorder, {:on_pre_enter, "open"}} in callbacks()

      # The parent's own history and counter do not change (R-018).
      assert ScreenManager.history(after_open) == []
      assert ScreenManager.navigations(after_open) == ScreenManager.navigations(manager)

      assert ScreenManager.nested_navigations(after_open) ==
               ScreenManager.nested_navigations(manager) + 1

      # "Back" inside the child returns focus to the opener.
      {:ok, after_back} =
        ScreenManager.dispatch_event(after_open, "back", press("recorder-back"))

      assert ScreenManager.nested_focus(after_back) == "open"
    end

    test "dispatch_event/3 applies the 4-element switch_to inside a child manager" do
      manager = ScreenManager.add(ScreenManager.new(), new!(Screens.OpenerParent))
      callbacks()

      # The "open" button is the Opener's widget inside the child manager;
      # the "switch" handler returns {:switch_to, :recorder, screen, %{item: 2}}.
      {:ok, after_switch} = ScreenManager.dispatch_event(manager, "switch", press("open"))

      inner = ScreenManager.current(after_switch).assigns.inner
      assert ScreenManager.current(inner).name == :recorder
      assert ScreenManager.current(inner).assigns.item == 2
      assert ScreenManager.history(inner) == []
      assert ScreenManager.last_navigation(inner) == :switch_to
      assert {:recorder, {:on_pre_enter, 2}} in callbacks()

      # The parent's own history and counter do not change (R-018).
      assert ScreenManager.history(after_switch) == []
      assert ScreenManager.navigations(after_switch) == ScreenManager.navigations(manager)

      assert ScreenManager.nested_navigations(after_switch) ==
               ScreenManager.nested_navigations(manager) + 1
    end
  end
end
