defmodule LiveViewNative.UI.TestTest do
  # Not async: the LiveViews run under the shared test endpoint, as in
  # test/live_view_native/ui/app_test.exs.
  use ExUnit.Case, async: false

  # Compiling this module proves that `use` avoids the ambiguity between
  # `tap/2` and `Kernel.tap/2`: the tests below call `tap(view, "inc")`.
  use LiveViewNative.UI.Test

  import ExUnit.CaptureLog
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias LiveViewNative.UI.{Event, TestRenderer, TestWidgets, Widget, Widgets}
  alias LiveViewNative.UI.Test, as: UITest

  @endpoint LiveViewNativeTest.Endpoint

  setup do
    conn =
      build_conn()
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.put_req_header("accept", "text/html")

    {:ok, conn: conn}
  end

  defp observed_view(conn, path) do
    {:ok, view, _html} = live(conn, path)
    send(view.pid, {:observe, self()})
    view
  end

  defp renderer_tree do
    Widget.new("Column", [id: "root"], [
      Widget.new("Text", [id: "greeting"], ["Hello", "world"]),
      Widget.new("Button", id: "ok", label: "OK", events: [on_press: "ok"])
    ])
  end

  describe "use LiveViewNative.UI.Test" do
    test "imports tap/2 without Kernel.tap/2", %{conn: conn} do
      view = observed_view(conn, "/ui/counter")
      assert %Phoenix.LiveViewTest.View{} = tap(view, "inc")
      # Kernel.tap/2 is still reachable when qualified.
      assert Kernel.tap(1, fn _ -> :ok end) == 1
    end
  end

  describe "find/2 on a view" do
    test "returns the widget, or nil for an unknown or non-binary id", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/counter")

      assert %Widget{type: "Text", id: "count", children: ["0"]} = find(view, "count")
      assert find(view, "missing") == nil
      assert find(view, nil) == nil
      assert find(view, 42) == nil
    end

    test "returns the default-filled widget", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/counter")

      inc = find(view, "inc")
      assert inc.props.variant == :filled
      assert inc.props.disabled == false
    end

    test "sees disabled actions applied, as the app renders them", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/hotkeys")
      assert find(view, "save").props.disabled == false

      send(view.pid, {:set_enabled, :save, false})

      assert find(view, "save").props.disabled == true
      assert has_element?(view, ~s(button[id="save"][disabled]))
    end

    test "sees state changes sent to the LiveView before the call", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/counter")
      send(view.pid, {:set, 7})
      assert find(view, "count").children == ["7"]
    end
  end

  describe "a TestRenderer state" do
    test "works with find/2 and assert_widget/2" do
      {:ok, state} = TestRenderer.render(renderer_tree(), defs: Widgets.core())

      assert %Widget{type: "Button", id: "ok"} = find(state, "ok")
      assert find(state, "missing") == nil
      assert find(state, nil) == nil

      assert %Widget{id: "greeting"} =
               assert_widget(state,
                 id: "greeting",
                 type: "Text",
                 text: "Hello world",
                 role: :text,
                 name: "Hello world"
               )

      assert_widget(state, id: "ok", role: :button, name: "OK", state: [disabled: false])
      assert_widget(state, id: "root", text: "Hello world")
    end

    test "without :defs, accessibility keys raise ArgumentError" do
      {:ok, state} = TestRenderer.render(renderer_tree(), [])

      assert_widget(state, id: "ok", type: "Button", props: [label: "OK"])

      assert_raise ArgumentError, ~r/needs widget definitions/, fn ->
        assert_widget(state, id: "ok", role: :button)
      end
    end

    test "tap/2 and enter_text/3 raise ArgumentError" do
      {:ok, state} = TestRenderer.render(renderer_tree(), defs: Widgets.core())

      assert_raise ArgumentError, ~r/no app to receive events/, fn -> tap(state, "ok") end

      assert_raise ArgumentError, ~r/no app to receive events/, fn ->
        enter_text(state, "ok", "a")
      end
    end
  end

  describe "invalid targets" do
    test "a view of a LiveView that does not use LiveViewNative.UI.App", %{conn: conn} do
      {:ok, view, _markup} = live(conn, "/thermo", _format: :gameboy)

      for fun <- [
            fn -> find(view, "x") end,
            fn -> assert_widget(view, id: "x") end,
            fn -> tap(view, "x") end,
            fn -> enter_text(view, "x", "a") end
          ] do
        error = assert_raise ArgumentError, fun
        assert error.message =~ "LiveViewNativeTest.ThermostatLive"
      end
    end

    test "any other value" do
      for fun <- [
            fn -> find(:foo, "x") end,
            fn -> assert_widget(:foo, id: "x") end,
            fn -> tap(:foo, "x") end,
            fn -> enter_text(:foo, "x", "a") end
          ] do
        error = assert_raise ArgumentError, fun
        assert error.message =~ ":foo"
      end
    end
  end

  describe "tap/2" do
    for path <- ["/ui/counter", "/ui/lvn"] do
      test "presses inc and delivers the on_press event on #{path}", %{conn: conn} do
        view = observed_view(conn, unquote(path))

        assert %Widget{} = view |> tap("inc") |> assert_widget(id: "count", text: "1")

        assert_received {:lvn_event, "inc",
                         %Event{
                           event: :on_press,
                           widget_id: "inc",
                           widget_type: "Button",
                           value: nil
                         }}

        assert render(element(view, "#count")) =~ ">1<"
      end
    end

    test "returns the view, so calls can be piped", %{conn: conn} do
      view = observed_view(conn, "/ui/counter")

      view |> tap("inc") |> tap("inc") |> tap("dec") |> assert_widget(id: "count", text: "1")
    end

    test "uses the rendered <button> with phx-click, which Enter and Space also trigger",
         %{conn: conn} do
      view = observed_view(conn, "/ui/counter")

      assert has_element?(view, ~s(button[id="inc"][phx-click]))
      {:ok, doc} = view |> render() |> Floki.parse_fragment()
      assert [{"button", _attrs, _children}] = Floki.find(doc, ~s([id="inc"]))

      tap(view, "inc")
      assert_received {:lvn_event, "inc", %Event{event: :on_press}}
    end

    test "refuses a disabled widget without sending anything", %{conn: conn} do
      view = observed_view(conn, "/ui/counter")
      send(view.pid, {:disable, "inc"})

      error = assert_raise ExUnit.AssertionError, fn -> tap(view, "inc") end
      assert error.message =~ "disabled"
      assert error.message =~ ~s("inc")

      refute_received {:lvn_event, _, _}
      assert_widget(view, id: "count", text: "0")
    end

    test "refuses a button disabled by its keymap action", %{conn: conn} do
      view = observed_view(conn, "/ui/hotkeys")
      send(view.pid, {:set_enabled, :save, false})

      error = assert_raise ExUnit.AssertionError, fn -> tap(view, "save") end
      assert error.message =~ "disabled"
      refute_received {:lvn_event, _, _}
    end

    test "refuses a widget without on_press and an unknown id", %{conn: conn} do
      view = observed_view(conn, "/ui/counter")

      error = assert_raise ExUnit.AssertionError, fn -> tap(view, "count") end
      assert error.message =~ ~s("count")
      assert error.message =~ "on_press"

      error = assert_raise ExUnit.AssertionError, fn -> tap(view, "missing") end
      assert error.message =~ ~s("missing")

      refute_received {:lvn_event, _, _}
    end

    test "returns the redirect tuple unchanged", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/redirect")
      assert {:error, {:live_redirect, %{to: "/ui/counter"}}} = tap(view, "nav")

      {:ok, view, _html} = live(conn, "/ui/redirect")
      assert {:error, {:redirect, %{to: "/"}}} = tap(view, "out")
    end
  end

  describe "enter_text/3" do
    test "refuses an unknown id, a widget without a string on_change, and sends nothing",
         %{conn: conn} do
      view = observed_view(conn, "/ui/counter")

      error = assert_raise ExUnit.AssertionError, fn -> enter_text(view, "missing", "x") end
      assert error.message =~ ~s("missing")

      for id <- ["inc", "count"] do
        error = assert_raise ExUnit.AssertionError, fn -> enter_text(view, id, "x") end
        assert error.message =~ inspect(id)
        assert error.message =~ "on_change"
      end

      refute_received {:lvn_event, _, _}
      assert_widget(view, id: "count", text: "0")
    end

    test "raises ArgumentError for non-binary text", %{conn: conn} do
      view = observed_view(conn, "/ui/counter")

      assert_raise ArgumentError, ~r/text to be a string/, fn -> enter_text(view, "inc", 1) end
      assert_raise ArgumentError, ~r/text to be a string/, fn -> enter_text(view, "inc", nil) end
      refute_received {:lvn_event, _, _}
    end

    test "refuses a disabled widget without sending anything", %{conn: conn} do
      {:ok, view, _html} =
        live_isolated(conn, LiveViewNativeTest.UI.TextInputAppLive,
          session: %{"disabled" => true, "observer" => self()}
        )

      assert find(view, "name").props.disabled == true

      log =
        capture_log(fn ->
          error = assert_raise ExUnit.AssertionError, fn -> enter_text(view, "name", "x") end
          assert error.message =~ "disabled"
          assert error.message =~ ~s("name")
        end)

      refute log =~ "ignored a widget event"
      refute_received {:lvn_event, _, _}
    end

    test "sends the params with render_hook/3 and returns the view", %{conn: conn} do
      {:ok, view, _html} =
        live_isolated(conn, LiveViewNativeTest.UI.TextInputAppLive,
          session: %{"disabled" => false, "observer" => self()}
        )

      # The fixture's own process renders an unbound Text (see its comment),
      # so the app's hook rejects the event. That proves enter_text/3 sent
      # it; the full delivery to handle_event/3 waits for a core input
      # widget (docs/adr/R-010.md, section 5).
      log =
        capture_log(fn ->
          assert %Phoenix.LiveViewTest.View{} = enter_text(view, "name", "hello")
        end)

      assert log =~ "ignored a widget event"
      assert log =~ ~s(lvn_widget="name")
      assert log =~ ~s(lvn_event="on_change")
      refute_received {:lvn_event, _, _}
    end

    # No core widget declares on_change yet, so no routed UI App can bind it
    # (docs/adr/R-010.md, section 5). These two tests prove the params
    # enter_text/3 sends decode into the right event and reach the app's
    # widget event hook.
    test "its params decode into an on_change event with the text" do
      tree =
        Widget.new("Column", [], [
          Widget.new("Field", id: "name", label: "Name", events: [on_change: "set_name"])
        ])

      assert {:ok, "set_name",
              %Event{
                event: :on_change,
                widget_id: "name",
                widget_type: "Field",
                value: "hello"
              }} =
               Event.decode(tree, [TestWidgets.Field], UITest.__change_params__("name", "hello"))
    end

    test "its params reach the app's widget event hook", %{conn: conn} do
      view = observed_view(conn, "/ui/counter")

      log =
        capture_log(fn ->
          render_hook(view, "inc", UITest.__change_params__("inc", "x"))
        end)

      assert [warning] =
               log |> String.split("\n") |> Enum.filter(&(&1 =~ "ignored a widget event"))

      assert warning =~ ":unbound_event"
      assert warning =~ ~s(lvn_widget="inc")
      assert warning =~ ~s(lvn_event="on_change")
      refute_received {:lvn_event, _, _}
      assert Process.alive?(view.pid)
      assert_widget(view, id: "count", text: "0")
    end
  end

  describe "toggle/2 and submit_text/2 (R-026)" do
    defp inputs_view(conn) do
      {:ok, view, _html} = live_isolated(conn, LiveViewNativeTest.UI.InputsAppLive)
      send(view.pid, {:observe, self()})
      _ = render(view)
      view
    end

    # Runs `fun`, expects one ExUnit.AssertionError, and checks that nothing
    # reached the app: no handler call and no rejected-event warning.
    defp refused(fun) do
      log =
        capture_log(fn ->
          error = assert_raise ExUnit.AssertionError, fun
          send(self(), {:refused, error.message})
        end)

      assert_received {:refused, message}
      refute log =~ "ignored a widget event"
      refute_received {:lvn_event, _, _}
      message
    end

    test "fail clearly for an unknown id, without sending", %{conn: conn} do
      view = inputs_view(conn)

      assert refused(fn -> toggle(view, "missing") end) ==
               ~s(toggle/2: no widget has id "missing")

      assert refused(fn -> submit_text(view, "missing") end) ==
               ~s(submit_text/2: no widget has id "missing")
    end

    test "fail for a widget of the wrong role, without sending", %{conn: conn} do
      view = inputs_view(conn)

      assert refused(fn -> toggle(view, "name") end) ==
               ~s(toggle/2: widget "name" \(TextField\) is not a checkbox, switch or radio)

      assert refused(fn -> toggle(view, "size-label") end) =~ "is not a checkbox, switch or radio"

      assert refused(fn -> submit_text(view, "terms") end) ==
               ~s(submit_text/2: widget "terms" \(Checkbox\) is not a text field)
    end

    test "fail for an unbound event, without sending", %{conn: conn} do
      view = inputs_view(conn)

      assert refused(fn -> toggle(view, "plain") end) ==
               ~s(toggle/2: widget "plain" \(Checkbox\) has no bound on_change)

      assert refused(fn -> submit_text(view, "secret") end) ==
               ~s(submit_text/2: widget "secret" \(TextField\) has no bound on_submit)
    end

    test "fail with \"disabled\" for a disabled widget, without sending", %{conn: conn} do
      view = inputs_view(conn)

      for id <- ~w(terms notify size-s name) do
        send(view.pid, {:disable, id})
      end

      _ = render(view)

      for id <- ~w(terms notify size-s) do
        assert refused(fn -> toggle(view, id) end) == ~s(toggle/2: widget "#{id}" is disabled)
      end

      assert refused(fn -> submit_text(view, "name") end) ==
               ~s(submit_text/2: widget "name" is disabled)

      assert refused(fn -> enter_text(view, "name", "x") end) =~ "disabled"
    end

    test "raise ArgumentError for a TestRenderer state" do
      {:ok, state} = TestRenderer.render(renderer_tree(), defs: Widgets.core())
      assert_raise ArgumentError, ~r/toggle\/2/, fn -> toggle(state, "ok") end
      assert_raise ArgumentError, ~r/submit_text\/2/, fn -> submit_text(state, "ok") end
    end

    test "enter_text/3 on a core TextField sends through the rendered input", %{conn: conn} do
      view = inputs_view(conn)
      assert %Phoenix.LiveViewTest.View{} = enter_text(view, "name", "Ann")

      assert_receive {:lvn_event, "set_name",
                      %Event{event: :on_change, widget_id: "name", value: "Ann"}}
    end
  end

  # `UITest.submit_form/2` is called by its full name, because
  # Phoenix.LiveViewTest, imported above, has its own submit_form/2.
  describe "submit_form/2 (R-028)" do
    defp form_view(conn) do
      {:ok, view, _html} = live_isolated(conn, LiveViewNativeTest.UI.FormAppLive)
      send(view.pid, {:observe, self()})
      _ = render(view)
      view
    end

    defp refused_submit(fun) do
      log =
        capture_log(fn ->
          error = assert_raise ExUnit.AssertionError, fun
          send(self(), {:refused, error.message})
        end)

      assert_received {:refused, message}
      refute log =~ "ignored a widget event"
      refute_received {:lvn_event, _, _}
      message
    end

    test "fails for an unknown id and for a widget that is not a form, without sending", %{
      conn: conn
    } do
      view = form_view(conn)

      assert refused_submit(fn -> UITest.submit_form(view, "missing") end) ==
               ~s(submit_form/2: no widget has id "missing")

      assert refused_submit(fn -> UITest.submit_form(view, "email") end) ==
               ~s(submit_form/2: widget "email" \(TextField\) is not a form)

      # Still nothing recorded: the errors stay hidden.
      refute render(view) =~ ~s(role="alert")
    end

    test "submits the rendered <form> and returns the view", %{conn: conn} do
      view = form_view(conn)

      send(
        view.pid,
        {:set_data, %{email: "a@b.c", password: "12345678", terms: true, size: "s"}}
      )

      assert %Phoenix.LiveViewTest.View{} = UITest.submit_form(view, "signup")

      assert_receive {:lvn_event, "signup",
                      %Event{event: :on_submit, widget_id: "signup", widget_type: "Form"}}
    end

    test "raises ArgumentError for a TestRenderer state" do
      {:ok, state} = TestRenderer.render(renderer_tree(), defs: Widgets.core())
      assert_raise ArgumentError, ~r/submit_form\/2/, fn -> UITest.submit_form(state, "ok") end
    end

    test "assert_widget/2 compares description:", %{conn: conn} do
      view = form_view(conn)
      assert_widget(view, id: "email", description: nil)

      UITest.submit_form(view, "signup")
      assert_widget(view, id: "email", description: "can't be blank")

      error =
        assert_raise ExUnit.AssertionError, fn ->
          assert_widget(view, id: "email", description: "wrong")
        end

      assert error.message =~ ~s(widget "email" does not match)
      assert error.message =~ "description"
      assert error.message =~ "can't be blank"
    end
  end

  describe "set_value/3 (R-027)" do
    defp choice_view(conn) do
      {:ok, view, _html} = live_isolated(conn, LiveViewNativeTest.UI.ChoiceInputsAppLive)
      send(view.pid, {:observe, self()})
      _ = render(view)
      view
    end

    # As `refused/1` above, kept separate so the two describes stay
    # independent.
    defp set_value_refused(fun) do
      log =
        capture_log(fn ->
          error = assert_raise ExUnit.AssertionError, fun
          send(self(), {:refused, error.message})
        end)

      assert_received {:refused, message}
      refute log =~ "ignored a widget event"
      refute_received {:lvn_event, _, _}
      message
    end

    test "fails for an unknown id, another role and an unbound on_change", %{conn: conn} do
      view = choice_view(conn)

      assert set_value_refused(fn -> set_value(view, "missing", 1) end) ==
               ~s(set_value/3: no widget has id "missing")

      assert set_value_refused(fn -> set_value(view, "start", "2027-01-01") end) ==
               ~s(set_value/3: widget "start" \(DatePicker\) is not a slider or dropdown)

      assert set_value_refused(fn -> set_value(view, "fixed", 20) end) ==
               ~s(set_value/3: widget "fixed" \(Slider\) has no bound on_change)
    end

    test "fails with \"disabled\" for a disabled slider or dropdown", %{conn: conn} do
      view = choice_view(conn)
      send(view.pid, {:disable, "volume"})
      send(view.pid, {:disable, "size"})
      _ = render(view)

      assert set_value_refused(fn -> set_value(view, "volume", 50) end) ==
               ~s(set_value/3: widget "volume" is disabled)

      assert set_value_refused(fn -> set_value(view, "size", "m") end) ==
               ~s(set_value/3: widget "size" is disabled)
    end

    test "fails for a slider value outside min..max or not a number", %{conn: conn} do
      view = choice_view(conn)

      assert set_value_refused(fn -> set_value(view, "volume", 120) end) ==
               ~s(set_value/3: slider "volume" value 120 is outside 0..100)

      assert set_value_refused(fn -> set_value(view, "volume", -1) end) =~ "outside 0..100"
      assert set_value_refused(fn -> set_value(view, "ratio", 1.5) end) =~ "outside 0..1"
      assert set_value_refused(fn -> set_value(view, "volume", "50") end) =~ "takes a number"
    end

    test "fails for a dropdown value that is no item or a disabled item", %{conn: conn} do
      view = choice_view(conn)

      assert set_value_refused(fn -> set_value(view, "size", "xl") end) ==
               ~s(set_value/3: dropdown "size" value "xl" is not an enabled item of the dropdown)

      assert set_value_refused(fn -> set_value(view, "size", "s") end) =~
               "is not an enabled item"

      assert set_value_refused(fn -> set_value(view, "size", 1) end) =~ "takes an item value"
    end

    test "sends through the rendered control on success", %{conn: conn} do
      view = choice_view(conn)
      assert %Phoenix.LiveViewTest.View{} = set_value(view, "volume", 0)
      assert_receive {:lvn_event, "volume", %Event{event: :on_change, value: 0}}

      assert %Phoenix.LiveViewTest.View{} = set_value(view, "size", "m")
      assert_receive {:lvn_event, "size", %Event{event: :on_change, value: "m"}}
    end

    test "raises ArgumentError for a TestRenderer state" do
      {:ok, state} = TestRenderer.render(renderer_tree(), defs: Widgets.core())
      assert_raise ArgumentError, ~r/set_value\/3/, fn -> set_value(state, "ok", 1) end
    end
  end

  describe "assert_widget/2" do
    test "checks screen reader semantics and returns the widget", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/counter")

      assert %Widget{id: "inc", type: "Button"} =
               assert_widget(view, id: "inc", role: :button, name: "+", state: [disabled: false])

      assert %Widget{id: "count"} = assert_widget(view, id: "count", role: :text, name: "0")
      assert_widget(view, id: "inc", type: "Button", value: nil)
    end

    test "reports a disabled state", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/counter")
      send(view.pid, {:disable, "inc"})

      assert_widget(view, id: "inc", state: [disabled: true], props: [disabled: true])
    end

    test "lists every mismatched key in one AssertionError", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/counter")

      error =
        assert_raise ExUnit.AssertionError, fn ->
          assert_widget(view, id: "inc", name: "Add", role: :text)
        end

      assert error.message =~ ~s(:name expected "Add", got "+")
      assert error.message =~ ~s(:role expected :text, got :button)
    end

    test "reports props, state, type and text mismatches", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/counter")

      error =
        assert_raise ExUnit.AssertionError, fn ->
          assert_widget(view,
            id: "inc",
            type: "Text",
            text: "-",
            props: [label: "+", variant: :outlined],
            state: [disabled: true]
          )
        end

      assert error.message =~ ~s(:type expected "Text", got "Button")
      assert error.message =~ ~s(:text expected "-", got "")
      assert error.message =~ ~s(props :variant expected :outlined, got :filled)
      assert error.message =~ ~s(state :disabled expected true, got false)
      refute error.message =~ ":label"
    end

    test ":props and :state are subset matches", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/counter")

      assert_widget(view, id: "inc", props: [label: "+"])
      assert_widget(view, id: "inc", state: [])
    end

    test "fails naming the id when no widget has it", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/counter")

      error = assert_raise ExUnit.AssertionError, fn -> assert_widget(view, id: "missing") end
      assert error.message =~ ~s(no widget has id "missing")
    end

    test "raises ArgumentError for bad expectations", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/counter")

      assert_raise ArgumentError, ~r/requires an :id/, fn -> assert_widget(view, type: "Text") end

      assert_raise ArgumentError, ~r/unknown key :foo/, fn ->
        assert_widget(view, id: "inc", foo: 1)
      end

      assert_raise ArgumentError, ~r/:props to be a keyword list/, fn ->
        assert_widget(view, id: "inc", props: :x)
      end

      assert_raise ArgumentError, ~r/:state to be a keyword list/, fn ->
        assert_widget(view, id: "inc", state: %{disabled: false})
      end

      assert_raise ArgumentError, ~r/keyword list of expectations/, fn ->
        assert_widget(view, "inc")
      end
    end
  end

  # R-064 (docs/adr/R-064.md, D9): keys of the OS and of screen readers.
  describe "assert_accessible/1 and system shortcuts (2.1.4)" do
    alias LiveViewNative.UI.Action
    alias LiveViewNative.UI.Action.Keymap
    alias LiveViewNativeTest.UI.HotkeyMenu

    defp remap!(view, id, hotkey) do
      send(view.pid, {:remap, id, :all, hotkey, self()})
      assert_receive {:remapped, {:ok, _keymap}}
    end

    test "fails with :system_shortcut for a reserved hotkey and passes once it is remapped",
         %{conn: conn} do
      {:ok, view, _html} = live_isolated(conn, HotkeyMenu.AppLive)

      problems = UITest.accessibility_problems(view)

      assert Enum.map(problems, &{&1.reason, &1.wcag}) ==
               List.duplicate({:system_shortcut, ["2.1.4"]}, 3)

      [windows, linux, macos] = Enum.map(problems, & &1.message)
      assert windows =~ ":windows hotkey Alt+F4 of :close_window belongs to the operating system"
      assert linux =~ ":linux hotkey Alt+F4 of :close_window"
      assert macos =~ ":macos hotkey Control+Alt+A of :voiceover belongs to the screen reader"
      assert macos =~ "(WCAG 2.1.4)"
      assert Enum.all?(problems, &(&1.path == nil and &1.id == nil and &1.type == nil))

      error = assert_raise ExUnit.AssertionError, fn -> assert_accessible(view) end
      assert error.message =~ ":system_shortcut"

      remap!(view, :voiceover, "Mod+Shift+A")
      remap!(view, :close_window, "Mod+Shift+W")

      assert UITest.accessibility_problems(view) == []
      assert assert_accessible(view) === view
    end

    test "a renderer state with such a keymap gets the same problem" do
      {:ok, state} =
        TestRenderer.render(Widget.new("Text", [id: "t"], ["Doc"]), defs: Widgets.core())

      {:ok, keymap} =
        Keymap.new([
          Action.new!(id: :speak, label: "Speak", hotkeys: %{default: "Ctrl+Option+A"})
        ])

      assert [%{reason: :system_shortcut, message: message}] =
               UITest.accessibility_problems(state, keymap: keymap)

      assert message =~ ":macos"

      {:ok, fixed} = Keymap.remap(keymap, :speak, :macos, "Mod+Shift+A")
      assert UITest.accessibility_problems(state, keymap: fixed) == []
    end
  end
end
