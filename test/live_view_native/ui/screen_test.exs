defmodule LiveViewNative.UI.ScreenTest do
  # See docs/adr/R-012.md. Every screen call is a plain function call, so the
  # tests need no LiveView and can run async.
  use ExUnit.Case, async: true
  use LiveViewNative.UI.Test

  alias LiveViewNative.UI.{Event, Screen, Template, TestRenderer, Widget, WidgetDef, Widgets}
  alias LiveViewNative.UI.Widgets.Text
  alias LiveViewNativeTest.UI.Screens

  doctest LiveViewNative.UI.Screen

  # Helpers

  defp compile(source) do
    name = "LiveViewNative.UI.ScreenTest.Compiled#{System.unique_integer([:positive])}"
    fn -> Code.compile_string(String.replace(source, "MODULE", name)) end
  end

  defp screen_source(opts) do
    """
    defmodule MODULE do
      use LiveViewNative.UI.Screen#{opts}
      def render(_assigns), do: LiveViewNative.UI.Widget.new("Text", [], ["x"])
    end
    """
  end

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

  # Two screens built with `new/2`, with the mount messages already drained.
  defp screens_a_b do
    a = new!(Screens.A)
    b = new!(Screens.B)
    assert callbacks() == [{:a, :mount}, {:b, :mount}]
    {a, b}
  end

  defp event(handler) do
    %Event{event: :on_press, widget_id: handler, widget_type: "Button", value: nil}
  end

  describe "use LiveViewNative.UI.Screen" do
    test "defines __screen__/0 with the name and the title" do
      assert Screens.Login.__screen__() ==
               %{name: :login, title: "Log in", retain: true, lazy: false, children: []}
    end

    test "sets the behaviour" do
      behaviours = Screens.Login.module_info(:attributes) |> Keyword.get_values(:behaviour)
      assert [Screen] in behaviours
    end

    test "a valid definition compiles" do
      assert [{module, _binary}] = compile(screen_source(~s(, name: :ok, title: "OK"))).()

      assert module.__screen__() ==
               %{name: :ok, title: "OK", retain: true, lazy: false, children: []}
    end

    test "a missing :name raises ArgumentError" do
      assert_raise ArgumentError,
                   ~r/requires :name, a literal atom/,
                   compile(screen_source(~s(, title: "T")))
    end

    test "a non-atom :name raises ArgumentError" do
      for name <- [~s("login"), "nil", "true", "Foo", "@name"] do
        message =
          if name == "nil", do: ~r/requires :name/, else: ~r/expects :name to be a literal atom/

        assert_raise ArgumentError,
                     message,
                     compile(screen_source(~s(, name: #{name}, title: "T")))
      end
    end

    test "a missing :title raises ArgumentError" do
      assert_raise ArgumentError,
                   ~r/requires :title, non-blank text .*WCAG 2\.4\.2/,
                   compile(screen_source(", name: :t"))
    end

    test "a blank :title raises ArgumentError" do
      for title <- [~s(""), ~s("  ")] do
        assert_raise ArgumentError,
                     ~r/expects :title to be non-blank text.*WCAG 2\.4\.2.*got: #{Regex.escape(title)}/,
                     compile(screen_source(", name: :t, title: #{title}"))
      end
    end

    test "a non-text :title raises ArgumentError" do
      for title <- ["42", "nil", ":title", "@title"] do
        assert_raise ArgumentError,
                     ~r/expects :title to be non-blank text.*got: #{Regex.escape(title)}/,
                     compile(screen_source(", name: :t, title: #{title}"))
      end
    end

    test "an unknown option raises ArgumentError" do
      assert_raise ArgumentError,
                   ~r/got the unknown option :foo, allowed options are: \[:name, :title, :retain, :lazy, :children\]/,
                   compile(screen_source(~s(, name: :t, title: "T", foo: 1)))
    end

    test "options that are not a keyword list raise ArgumentError" do
      assert_raise ArgumentError,
                   ~r/expects a keyword list of options/,
                   compile(screen_source(", :login"))
    end

    test "a module without render/1 raises CompileError that mentions render/1" do
      source = """
      defmodule MODULE do
        use LiveViewNative.UI.Screen, name: :t, title: "T"
        defp render(_assigns), do: nil
        def unused, do: render(nil)
      end
      """

      error = assert_raise CompileError, compile(source)
      assert Exception.message(error) =~ "must define render/1"
    end
  end

  describe "new/2 and mount" do
    test "calls mount/2 with the params and returns the assigns it set" do
      assert {:ok, screen} = Screen.new(Screens.Login, %{"id" => "1"})

      assert screen == %Screen{
               module: Screens.Login,
               name: :login,
               title: "Log in",
               assigns: %{id: "1", count: 0},
               params: %{"id" => "1"}
             }
    end

    test "params default to an empty map" do
      assert {:ok, %Screen{assigns: %{id: nil}}} = Screen.new(Screens.Login)
    end

    test "a screen without mount/2 gets empty assigns" do
      assert {:ok, %Screen{module: Screens.Plain, name: :plain, title: "Plain", assigns: %{}}} =
               Screen.new(Screens.Plain)
    end

    test "a wrong mount/2 return raises ArgumentError naming the module, mount/2 and the value" do
      error = assert_raise ArgumentError, fn -> Screen.new(Screens.BadMount) end
      message = Exception.message(error)
      assert message =~ "LiveViewNativeTest.UI.Screens.BadMount.mount/2 must return"
      assert message =~ "{:error, :nope}"
    end

    test "a module that is not a screen raises ArgumentError" do
      for module <- [String, :nope, "x"] do
        assert_raise ArgumentError, ~r/is not a screen/, fn -> Screen.new(module) end
      end
    end

    test "params that are not a map raise ArgumentError" do
      assert_raise ArgumentError, ~r/params to be a map/, fn ->
        Screen.new(Screens.Login, :bad)
      end
    end

    test "runs mount exactly once and no lifecycle callback" do
      new!(Screens.A, %{"x" => 1})
      assert callbacks() == [{:a, :mount}]
    end
  end

  describe "assign/2, assign/3 and update/3" do
    setup do
      %{screen: new!(Screens.Plain)}
    end

    test "assign/2 merges a keyword list", %{screen: screen} do
      screen = Screen.assign(screen, a: 1, b: 2)
      assert screen.assigns == %{a: 1, b: 2}
      assert Screen.assign(screen, a: 3).assigns == %{a: 3, b: 2}
    end

    test "assign/2 merges a map", %{screen: screen} do
      assert Screen.assign(screen, %{a: 1}).assigns == %{a: 1}
    end

    test "assign/2 rejects other values", %{screen: screen} do
      for attrs <- [[1, 2], %{"a" => 1}, :a] do
        assert_raise ArgumentError, fn -> Screen.assign(screen, attrs) end
      end

      assert_raise ArgumentError, fn -> Screen.assign(%{}, a: 1) end
    end

    test "assign/3 puts one key and requires an atom key", %{screen: screen} do
      assert Screen.assign(screen, :a, 1).assigns == %{a: 1}
      assert_raise ArgumentError, fn -> Screen.assign(screen, "a", 1) end
    end

    test "update/3 applies the function and raises KeyError for a missing key", %{
      screen: screen
    } do
      screen = Screen.assign(screen, :count, 1)
      assert Screen.update(screen, :count, &(&1 + 1)).assigns == %{count: 2}
      assert_raise KeyError, fn -> Screen.update(screen, :missing, & &1) end
      assert_raise ArgumentError, fn -> Screen.update(screen, :count, fn -> 1 end) end
    end

    test "never adds __changed__", %{screen: screen} do
      screen = screen |> Screen.assign(a: 1) |> Screen.assign(:b, 2) |> Screen.update(:a, & &1)
      refute Map.has_key?(screen.assigns, :__changed__)
    end
  end

  describe "callback order" do
    test "switch(a, b) runs the four callbacks in order" do
      {a, b} = screens_a_b()
      Screen.switch(a, b)

      assert callbacks() == [
               {:a, :on_pre_leave},
               {:b, :on_pre_enter},
               {:a, :on_leave},
               {:b, :on_enter}
             ]
    end

    test "switch(nil, b) runs only the callbacks of b" do
      {_a, b} = screens_a_b()
      assert {nil, _b} = Screen.switch(nil, b)
      assert callbacks() == [{:b, :on_pre_enter}, {:b, :on_enter}]
    end

    test "begin_switch/2 runs only the pre callbacks" do
      {a, b} = screens_a_b()
      Screen.begin_switch(a, b)
      assert callbacks() == [{:a, :on_pre_leave}, {:b, :on_pre_enter}]

      Screen.begin_switch(nil, b)
      assert callbacks() == [{:b, :on_pre_enter}]
    end

    test "finish_switch/2 runs only on_leave and on_enter" do
      {a, b} = screens_a_b()
      Screen.finish_switch(a, b)
      assert callbacks() == [{:a, :on_leave}, {:b, :on_enter}]

      Screen.finish_switch(nil, b)
      assert callbacks() == [{:b, :on_enter}]
    end

    test "assigns changed in a callback reach the next callback and the result" do
      {a, b} = screens_a_b()

      {a1, b1} = Screen.begin_switch(a, b)
      assert a1.assigns.trail == [:on_pre_leave]
      assert b1.assigns.trail == [:on_pre_enter]

      {a2, b2} = Screen.finish_switch(a1, b1)
      assert a2.assigns.trail == [:on_pre_leave, :on_leave]
      assert b2.assigns.trail == [:on_pre_enter, :on_enter]

      assert Screen.switch(a, b) == {a2, b2}
    end

    test "a screen without lifecycle callbacks switches and comes back unchanged" do
      plain = new!(Screens.Plain)
      login = new!(Screens.Login)

      assert Screen.switch(plain, login) == {plain, login}
      assert Screen.switch(login, plain) == {login, plain}
      assert Screen.switch(nil, plain) == {nil, plain}
    end

    test "a wrong callback return raises ArgumentError naming the module and the callback" do
      bad = new!(Screens.BadEnter)

      error = assert_raise ArgumentError, fn -> Screen.switch(nil, bad) end
      message = Exception.message(error)
      assert message =~ "LiveViewNativeTest.UI.Screens.BadEnter.on_enter/1 must return"
      assert message =~ "got: :ok"

      # begin_switch/2 alone does not reach on_enter/1.
      assert {nil, ^bad} = Screen.begin_switch(nil, bad)
    end

    test "a wrong return from every lifecycle callback names the module and the callback" do
      plain = new!(Screens.Plain)
      bad_leave = new!(Screens.BadLeave)
      bad_pre_enter = new!(Screens.BadPreEnter)

      assert_raise ArgumentError,
                   ~r/BadLeave\.on_pre_leave\/1 must return .*got: \{:noreply, /,
                   fn -> Screen.begin_switch(bad_leave, plain) end

      assert_raise ArgumentError,
                   ~r/BadLeave\.on_leave\/1 must return .*got: nil/,
                   fn -> Screen.finish_switch(bad_leave, plain) end

      assert_raise ArgumentError,
                   ~r/BadPreEnter\.on_pre_enter\/1 must return .*got: \{:ok, :not_a_screen\}/,
                   fn -> Screen.begin_switch(plain, bad_pre_enter) end
    end

    test "a callback that changes the name raises ArgumentError" do
      renaming = new!(Screens.Renaming)

      assert_raise ArgumentError,
                   ~r/Renaming\.on_pre_enter\/1 must return .* same module, name and title/,
                   fn -> Screen.switch(nil, renaming) end
    end

    test "a switch from a screen to itself raises ArgumentError" do
      {a, _b} = screens_a_b()

      for fun <- [&Screen.switch/2, &Screen.begin_switch/2, &Screen.finish_switch/2] do
        assert_raise ArgumentError, ~r/cannot switch from screen :a .* to itself/, fn ->
          fun.(a, a)
        end
      end

      assert callbacks() == []
    end

    test "arguments that are not screens raise ArgumentError" do
      {a, _b} = screens_a_b()
      assert_raise ArgumentError, fn -> Screen.switch(:x, a) end
      assert_raise ArgumentError, fn -> Screen.switch(a, nil) end
      assert_raise ArgumentError, fn -> Screen.switch(a, %{}) end
    end
  end

  describe "tree/2" do
    test "a %Widget{} result equals WidgetDef.validate_tree/2 for the same input" do
      screen = new!(Screens.Login)
      expected = WidgetDef.validate_tree(Screens.Login.render(screen.assigns), Widgets.core())

      assert {:ok, %Widget{}} = expected
      assert Screen.tree(screen) == expected
      assert Screen.tree(screen, widgets: Widgets.core()) == expected
    end

    test "a ~LVN result equals Template.to_widget/2 for the same input" do
      screen = new!(Screens.Template)

      expected =
        Template.to_widget(Screens.Template.render(screen.assigns), widgets: Widgets.core())

      assert {:ok, %Widget{type: "Column", children: [_, _]}} = expected
      assert Screen.tree(screen) == expected
    end

    test "an unknown widget type returns the errors" do
      assert {:error, [%{reason: :unknown_widget_type} | _]} =
               Screen.tree(new!(Screens.Unknown))
    end

    test "a type missing from widgets: returns the errors" do
      assert {:error, [%{reason: :unknown_widget_type} | _]} =
               Screen.tree(new!(Screens.Login), widgets: [Text])
    end

    test "a render/1 result that is not a tree raises ArgumentError" do
      assert_raise ArgumentError,
                   ~r/Oops\.render\/1 must return a %LiveViewNative\.UI\.Widget\{\} or a ~LVN template, got: :oops/,
                   fn -> Screen.tree(new!(Screens.Oops)) end
    end

    test "bad options raise ArgumentError" do
      screen = new!(Screens.Login)
      assert_raise ArgumentError, ~r/unknown option :foo/, fn -> Screen.tree(screen, foo: 1) end
      assert_raise ArgumentError, fn -> Screen.tree(screen, :bad) end
      assert_raise ArgumentError, fn -> Screen.tree(:not_a_screen) end
    end
  end

  describe "dispatch_event/3" do
    test "calls handle_event/3 and returns the updated screen" do
      screen = new!(Screens.Login)
      screen = Screen.dispatch_event(screen, "inc", event("inc"))
      assert %Screen{assigns: %{count: 1}} = screen
      assert Screen.dispatch_event(screen, "inc", event("inc")).assigns.count == 2
    end

    test "a wrong return raises ArgumentError" do
      screen = new!(Screens.Login)

      assert_raise ArgumentError,
                   ~r/Login\.handle_event\/3 must return \{:noreply, %LiveViewNative\.UI\.Screen\{\}\}/,
                   fn -> Screen.dispatch_event(screen, "bad", event("bad")) end

      assert_raise ArgumentError, ~r/handle_event\/3 must return/, fn ->
        Screen.dispatch_event(screen, "rename", event("rename"))
      end
    end

    test "a module without handle_event/3 raises ArgumentError naming it and the handler" do
      assert_raise ArgumentError,
                   ~r/Plain does not define handle_event\/3, so it cannot handle "inc"/,
                   fn -> Screen.dispatch_event(new!(Screens.Plain), "inc", event("inc")) end
    end

    test "works on a struct built by hand, without new/2" do
      screen = %Screen{module: Screens.Login, name: :login, title: "Log in", assigns: %{count: 0}}
      assert Screen.dispatch_event(screen, "inc", event("inc")).assigns.count == 1
    end

    test "arguments of the wrong kind raise ArgumentError" do
      screen = new!(Screens.Login)
      assert_raise ArgumentError, fn -> Screen.dispatch_event(screen, "inc", %{}) end
      assert_raise ArgumentError, fn -> Screen.dispatch_event(screen, :inc, event("inc")) end
    end

    test "returns a navigation request with the new screen inside (R-014)" do
      home = new!(Screens.Home)
      details = new!(Screens.Details)

      assert {:push, :details, %Screen{name: :home, assigns: %{trail: [:open]}}} =
               Screen.dispatch_event(home, "open", event("open"))

      assert {:switch_to, :home, %Screen{name: :details, assigns: %{trail: [:home]}}} =
               Screen.dispatch_event(details, "home", event("home"))

      assert {:pop, %Screen{name: :details, assigns: %{trail: [:back]}}} =
               Screen.dispatch_event(details, "back", event("back"))
    end

    test "{:noreply, screen} still returns the bare screen (R-014)" do
      details = new!(Screens.Details)
      assert %Screen{assigns: %{count: 1}} = Screen.dispatch_event(details, "inc", event("inc"))
    end

    test "a wrong navigation request raises ArgumentError naming the module and the value" do
      details = new!(Screens.Details)

      for {handler, value} <- [
            {"bad_nav", ~s({:push, "home",)},
            {"oops", ":oops"},
            {"rename_nav", "name: :other"}
          ] do
        error =
          assert_raise ArgumentError, fn ->
            Screen.dispatch_event(details, handler, event(handler))
          end

        assert error.message =~
                 "LiveViewNativeTest.UI.Screens.Details.handle_event/3 must return " <>
                   "{:noreply, %LiveViewNative.UI.Screen{}}, {:push, name, " <>
                   "%LiveViewNative.UI.Screen{}}, {:switch_to, name, " <>
                   "%LiveViewNative.UI.Screen{}} or {:pop, %LiveViewNative.UI.Screen{}}"

        assert error.message =~ value
      end
    end
  end

  describe "dispatch_event/3 with assigns for the target (R-019)" do
    test "{:push, name, screen, keyword} is returned with the assigns as a map" do
      opener = new!(Screens.Opener)

      assert {:push, :recorder, %Screen{name: :opener}, %{item: "open"}} =
               Screen.dispatch_event(opener, "open", event("open"))
    end

    test "{:switch_to, name, screen, map} is returned with the same map" do
      opener = new!(Screens.Opener)

      assert {:switch_to, :recorder, %Screen{name: :opener}, %{item: 2}} =
               Screen.dispatch_event(opener, "switch", event("switch"))
    end

    test "with a repeated keyword key the last value wins" do
      assert {:push, :recorder, _screen, %{item: 2}} =
               Screen.dispatch_event(new!(Screens.Opener), "repeat", event("repeat"))
    end

    test "invalid assigns raise ArgumentError naming the module and the value" do
      opener = new!(Screens.Opener)

      for {handler, value} <- [
            {"bad", ~s("x")},
            {"bad_key", ~s(%{"k" => 1})},
            {"bad_switch", "[1]"}
          ] do
        error =
          assert_raise ArgumentError, fn ->
            Screen.dispatch_event(opener, handler, event(handler))
          end

        assert error.message =~ "LiveViewNativeTest.UI.Screens.Opener.handle_event/3 must return"
        assert error.message =~ "{:push, name, %LiveViewNative.UI.Screen{}, assigns}"
        assert error.message =~ "assigns as a map or keyword list with atom keys"
        assert error.message =~ value
      end
    end

    test "__valid_assigns__/1 accepts maps and keyword lists with atom keys only" do
      for valid <- [%{}, [], %{a: 1}, [a: 1], %{nil: 1, true: 2}] do
        assert Screen.__valid_assigns__(valid), inspect(valid)
      end

      for invalid <- ["x", nil, 1, %{"k" => 1}, [{"k", 1}], [1], [:a]] do
        refute Screen.__valid_assigns__(invalid), inspect(invalid)
      end
    end
  end

  describe "accessibility" do
    setup do
      screen = new!(Screens.Sample)
      {:ok, tree} = Screen.tree(screen)
      {:ok, state} = TestRenderer.render(tree, defs: Widgets.core())
      %{screen: screen, tree: tree, state: state}
    end

    test "the tree is the validated tree unchanged, with nothing added", %{
      screen: screen,
      tree: tree
    } do
      assert {:ok, ^tree} =
               WidgetDef.validate_tree(Screens.Sample.render(screen.assigns), Widgets.core())
    end

    test "the rendered tree passes assert_accessible/2", %{state: state} do
      assert assert_accessible(state) === state
    end

    test "the button is named by its label and the text exposes its value", %{state: state} do
      assert_widget(state, id: "go", role: :button, name: "Go")
      assert_widget(state, id: "greeting", role: :text, name: "Hello", text: "Hello")
    end

    test "the Button action prop passes through unchanged", %{state: state} do
      assert {:ok, go} = TestRenderer.find(state, "go")
      assert go.props.action == "go"
      assert go.events == %{on_press: "go"}
    end

    test "every screen has a non-blank title" do
      for module <- [Screens.Sample, Screens.Login, Screens.Plain] do
        assert String.trim(module.__screen__().title) != ""
      end
    end
  end

  describe "retain: and lazy: options (R-015)" do
    test "the defaults are retain: true and lazy: false" do
      assert [{module, _binary}] = compile(screen_source(~s(, name: :a, title: "A"))).()

      assert module.__screen__() ==
               %{name: :a, title: "A", retain: true, lazy: false, children: []}
    end

    test "__screen__/0 reflects both options" do
      source = screen_source(~s(, name: :a, title: "A", retain: false, lazy: true))
      assert [{module, _binary}] = compile(source).()

      assert module.__screen__() ==
               %{name: :a, title: "A", retain: false, lazy: true, children: []}

      assert Screens.LazyForget.__screen__() ==
               %{
                 name: :lazy_forget,
                 title: "Lazy forget",
                 retain: false,
                 lazy: true,
                 children: []
               }
    end

    test "a value that is not a literal true or false raises ArgumentError" do
      for {key, value} <- [
            retain: ~s("no"),
            retain: "nil",
            lazy: "1",
            lazy: "@x",
            retain: "some_call()",
            lazy: ":yes"
          ] do
        assert_raise ArgumentError,
                     ~r/expects #{inspect(key)} to be a literal true or false, got: #{Regex.escape(value)}$/,
                     compile(screen_source(~s(, name: :t, title: "T", #{key}: #{value})))
      end
    end
  end

  describe "lazy mounting and dropping (R-015)" do
    test "new/2 of a lazy screen calls no mount/2 and stores the params" do
      assert {:ok, screen} = Screen.new(Screens.LazyA, %{"x" => 1})

      assert callbacks() == []
      assert screen.assigns == %{}
      refute Screen.mounted?(screen)
      assert screen.params == %{"x" => 1}
      assert screen.lazy
      assert screen.retain
    end

    test "new/2 of a lazy screen still checks the params" do
      assert_raise ArgumentError, ~r/new\/2 expects params to be a map, got: :bad/, fn ->
        Screen.new(Screens.LazyA, :bad)
      end
    end

    test "new/2 of an eager screen calls mount/2 exactly once" do
      screen = new!(Screens.A, %{"y" => 2})

      assert callbacks() == [{:a, :mount}]
      assert Screen.mounted?(screen)
      assert screen.assigns.params == %{"y" => 2}
      assert screen.params == %{"y" => 2}
      refute screen.lazy
    end

    test "new/2 copies retain: false from the module" do
      screen = new!(Screens.Forget)
      callbacks()

      refute screen.retain
      assert Screen.mounted?(screen)
    end

    test "ensure_mounted/1 mounts an unmounted screen once with the stored params" do
      lazy = new!(Screens.LazyA, %{"x" => 1})
      mounted = Screen.ensure_mounted(lazy)

      assert callbacks() == [{:lazy_a, :mount}]
      assert Screen.mounted?(mounted)
      assert mounted.assigns == %{params: %{"x" => 1}, trail: []}
      assert mounted.params == %{"x" => 1}

      assert Screen.ensure_mounted(mounted) == mounted
      assert callbacks() == []
    end

    test "unmount/1 drops the assigns and calls no callback" do
      a = new!(Screens.A)
      callbacks()

      dropped = Screen.unmount(a)
      assert callbacks() == []
      assert dropped.assigns == %{}
      refute Screen.mounted?(dropped)
      assert %{dropped | assigns: a.assigns, mounted: true} == a

      remounted = Screen.ensure_mounted(dropped)
      assert callbacks() == [{:a, :mount}]
      assert remounted == a
    end

    test "ensure_mounted/1 starts from empty assigns" do
      a = new!(Screens.A)
      callbacks()
      stale = %{Screen.assign(a, :stale, true) | mounted: false}

      refute Map.has_key?(Screen.ensure_mounted(stale).assigns, :stale)
    end

    test "mounted?/1, ensure_mounted/1 and unmount/1 reject a non-screen" do
      for {fun, label} <- [
            {&Screen.mounted?/1, "mounted?/1"},
            {&Screen.ensure_mounted/1, "ensure_mounted/1"},
            {&Screen.unmount/1, "unmount/1"}
          ] do
        assert_raise ArgumentError,
                     ~r/#{Regex.escape(label)} expects a %LiveViewNative.UI.Screen\{\}, got: :nope/,
                     fn -> fun.(:nope) end
      end
    end

    test "a callback that changes retain, lazy, mounted or params raises ArgumentError" do
      message = fn callback ->
        ~r/Screens\.Tamper\.#{Regex.escape(callback)} must return .* same module, name and title, and unchanged retain, lazy, mounted and params/
      end

      for field <- ["retain", "lazy", "mounted", "params"] do
        # mount/2, through new/2 (the screen is eager).
        assert_raise ArgumentError, message.("mount/2"), fn ->
          Screen.new(Screens.Tamper, %{"mount" => field})
        end

        # on_pre_enter/1, through a switch.
        tamper = new!(Screens.Tamper, %{"enter" => field})

        assert_raise ArgumentError, message.("on_pre_enter/1"), fn ->
          Screen.switch(nil, tamper)
        end

        # handle_event/3.
        tamper = new!(Screens.Tamper)

        assert_raise ArgumentError, message.("handle_event/3"), fn ->
          Screen.dispatch_event(tamper, field, event(field))
        end
      end
    end
  end
end
