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
end
