defmodule LiveViewNative.UI.ScreenManagerSelectTest do
  # `ScreenManager.select/2` and the `{:select, name, screen}` request of
  # `handle_event/3` (docs/adr/R-030.md, D6), in flat and nested managers.
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.{Event, ScreenManager}
  alias LiveViewNativeTest.UI.ShellScreens

  defp flat, do: ShellScreens.manager([ShellScreens.FlatA, ShellScreens.FlatB])

  defp drain do
    receive do
      {:screen_callback, _name, _callback} -> drain()
    after
      0 -> :ok
    end
  end

  defp callbacks(acc \\ []) do
    receive do
      {:screen_callback, name, callback} -> callbacks([{name, callback} | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end

  defp press(id), do: %Event{event: :on_press, widget_id: id, widget_type: "Button"}

  defp summary(manager) do
    {ScreenManager.current(manager).name, ScreenManager.history(manager),
     ScreenManager.navigations(manager), ScreenManager.last_navigation(manager)}
  end

  describe "select/2" do
    test "with an atom or a string gives the same manager as switch_to/2" do
      expected = flat() |> ScreenManager.switch_to(:flat_b)
      drain()

      for name <- [:flat_b, "flat_b"] do
        selected = ScreenManager.select(flat(), name)
        assert summary(selected) == summary(expected)
        assert summary(selected) == {:flat_b, [], 1, :switch_to}
        assert ScreenManager.history(selected) == []
      end
    end

    test "runs the same callbacks as switch_to/2" do
      manager = flat()
      drain()
      ScreenManager.switch_to(manager, :flat_b)
      switch_log = callbacks()

      ScreenManager.select(manager, "flat_b")
      assert callbacks() == switch_log
      assert switch_log != []
    end

    test "on the current screen returns the manager unchanged and runs no callback" do
      manager = flat()
      drain()

      for name <- [:flat_a, "flat_a"] do
        assert ScreenManager.select(manager, name) === manager
      end

      assert ScreenManager.navigations(manager) == 0
      assert ScreenManager.last_navigation(manager) == nil
      assert callbacks() == []

      switched = ScreenManager.switch_to(manager, :flat_b)
      drain()
      same = ScreenManager.select(switched, "flat_b")
      assert same === switched
      assert ScreenManager.navigations(same) == 1
      assert ScreenManager.last_navigation(same) == :switch_to
      assert callbacks() == []
    end

    test "an unknown atom raises and lists the added screens" do
      error = assert_raise ArgumentError, fn -> ScreenManager.select(flat(), :nope) end
      assert error.message =~ "[:flat_a, :flat_b]"
    end

    test "a name that is neither an atom nor a string, or a non-manager, raises" do
      assert_raise ArgumentError, ~r/atom or a string/, fn -> ScreenManager.select(flat(), 1) end
      assert_raise ArgumentError, fn -> ScreenManager.select(%{}, :flat_a) end
    end

    test "a manager that is not started raises" do
      {:ok, a} = LiveViewNative.UI.Screen.new(ShellScreens.FlatA, %{})

      manager =
        ScreenManager.new(start: :manual)
        |> ScreenManager.add(a)

      assert_raise ArgumentError, ~r/started manager/, fn ->
        ScreenManager.select(manager, :flat_a)
      end
    end
  end

  describe "{:select, name, screen} in a flat manager" do
    test "a string or an atom switches like switch_to/2" do
      for handler <- ["string", "atom"] do
        {:ok, manager} = ScreenManager.dispatch_event(flat(), handler, press("go-flat_a"))
        assert summary(manager) == {:flat_b, [], 1, :switch_to}
      end
    end

    test "the current screen leaves the manager as it was" do
      manager = flat()
      {:ok, after_self} = ScreenManager.dispatch_event(manager, "self", press("go-flat_a"))
      assert summary(after_self) == summary(manager)
      assert ScreenManager.navigations(after_self) == 0
    end

    test "an unknown name raises ArgumentError" do
      assert_raise ArgumentError, ~r/unknown screen "no_such_screen"/, fn ->
        ScreenManager.dispatch_event(flat(), "unknown", press("go-flat_a"))
      end
    end
  end

  describe "{:select, name, screen} in a child manager" do
    defp nested, do: ShellScreens.manager([ShellScreens.ChildSelector])

    defp inner(manager),
      do: Map.fetch!(manager.screens, :parent).assigns.inner

    test "switches the child manager; the parent counts a nested navigation only" do
      manager = nested()
      drain()

      {:ok, after_select} =
        ScreenManager.dispatch_event(manager, "string", press("go-inner_a"))

      assert ScreenManager.current(inner(after_select)).name == :inner_b
      assert ScreenManager.navigations(inner(after_select)) == 1
      assert ScreenManager.navigations(after_select) == ScreenManager.navigations(manager)

      assert ScreenManager.nested_navigations(after_select) ==
               ScreenManager.nested_navigations(manager) + 1

      assert ScreenManager.last_navigation_scope(after_select) == :nested
      assert {:inner_a, :on_pre_leave} in callbacks()
    end

    test "the current child screen leaves both managers as they were" do
      manager = nested()
      {:ok, same} = ScreenManager.dispatch_event(manager, "self", press("go-inner_a"))
      assert ScreenManager.navigations(same) == ScreenManager.navigations(manager)
      assert ScreenManager.nested_navigations(same) == ScreenManager.nested_navigations(manager)
      assert ScreenManager.current(inner(same)).name == :inner_a
    end
  end
end

defmodule LiveViewNative.UI.ScreenManagerSelectAtomTest do
  # The atom table is global, so this check runs alone (`async: false`):
  # an async test of another module could create atoms while it measures
  # (docs/adr/R-030.md, D6).
  use ExUnit.Case, async: false

  alias LiveViewNative.UI.ScreenManager
  alias LiveViewNativeTest.UI.ShellScreens

  test "select/2 with an unknown string raises, lists the added screens and creates no atom" do
    manager = ShellScreens.manager([ShellScreens.FlatA, ShellScreens.FlatB])

    # The first raise loads the exception and assertion code, which adds
    # atoms of its own; do it once before measuring.
    assert_raise ArgumentError, fn -> ScreenManager.select(manager, "lvn_r030_warm_up") end

    name = "lvn_r030_never_an_atom_#{System.unique_integer([:positive])}"
    before = :erlang.system_info(:atom_count)

    error = assert_raise ArgumentError, fn -> ScreenManager.select(manager, name) end

    assert :erlang.system_info(:atom_count) == before
    assert_raise ArgumentError, fn -> String.to_existing_atom(name) end
    assert error.message =~ ~s(unknown screen "#{name}")
    assert error.message =~ "[:flat_a, :flat_b]"
  end
end
