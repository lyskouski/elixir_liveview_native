defmodule LiveViewNative.UI.AppTest do
  # Not async: the LiveViews run under the shared test endpoint, as in the
  # other integration tests.
  use ExUnit.Case, async: false

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias LiveViewNative.UI.{App, HTMLRenderer}
  alias LiveViewNative.UI.App.RenderError
  alias LiveViewNativeTest.UI.{CounterAppLive, LimitedAppLive}

  @endpoint LiveViewNativeTest.Endpoint

  # The hidden reporting element of the LvnEnvironment hook, rendered right
  # after `.lvn-app` (docs/adr/R-093.md, D8).
  @environment_element ~s(<div id="lvn-environment" phx-hook="LvnEnvironment" hidden></div>)

  @static_opts [
    at: "/live_view_native_ui",
    from: {:live_view_native, "priv/static"},
    only: ~w(live_view_native_ui.css)
  ]

  setup do
    conn =
      build_conn()
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.put_req_header("accept", "text/html")

    {:ok, conn: conn}
  end

  # Helpers

  defp with_layout(conn) do
    Phoenix.Controller.put_root_layout(conn, html: {LiveViewNativeTest.UI.Layouts, :root})
  end

  defp expected_html(count \\ 0, disabled \\ MapSet.new()) do
    {:ok, html} =
      HTMLRenderer.render_to_string(
        CounterAppLive.widget_tree(%{count: count, disabled: disabled})
      )

    html
  end

  # The `div.lvn-app` element of an HTML document or fragment.
  defp app_node(html) do
    {:ok, doc} = Floki.parse_document(html)
    assert [node] = Floki.find(doc, "div.lvn-app")
    node
  end

  # The HTML inside `div.lvn-app`, as the LiveView test client serializes it.
  defp app_html(html) do
    {"div", _attrs, children} = app_node(html)
    Floki.raw_html(children)
  end

  defp ids(html, selector) do
    html |> app_node() |> Floki.find(selector) |> Enum.flat_map(&Floki.attribute(&1, "id"))
  end

  # Every attribute name in the wrapper and its subtree.
  defp attribute_names(html) do
    node = app_node(html)

    [node | Floki.find(node, "*")]
    |> Enum.flat_map(fn {_tag, attrs, _children} -> Enum.map(attrs, &elem(&1, 0)) end)
    |> Enum.uniq()
  end

  defp unwrap(%Plug.Conn.WrapperError{reason: reason}), do: unwrap(reason)
  defp unwrap(exception), do: exception

  defp compile(source) do
    name = "LiveViewNative.UI.AppTest.Compiled#{System.unique_integer([:positive])}"

    fn -> Code.compile_string(String.replace(source, "MODULE", name)) end
  end

  describe "render" do
    test "the connected render holds exactly the HTMLRenderer output", %{conn: conn} do
      {:ok, _view, html} = live(conn, "/ui/counter")

      assert app_html(html) == expected_html()
    end

    test "the disconnected render holds the same widget HTML", %{conn: conn} do
      {:ok, _view, html} = live(conn, "/ui/counter")

      body = conn |> get("/ui/counter") |> html_response(200)

      assert body =~ ~s(<div class="lvn-app">) <> expected_html() <> "</div>"
      assert app_html(body) == app_html(html)
    end

    test "the ~LVN screen renders the same HTML as the Widget.new/3 screen", %{conn: conn} do
      {:ok, _view, counter} = live(conn, "/ui/counter")
      {:ok, _view, lvn} = live(conn, "/ui/lvn")

      assert app_html(lvn) == app_html(counter)

      body = conn |> get("/ui/lvn") |> html_response(200)
      assert body =~ ~s(<div class="lvn-app">) <> expected_html() <> "</div>"
    end

    test "the ~LVN screen follows updates like the Widget.new/3 screen", %{conn: conn} do
      {:ok, counter, _} = live(conn, "/ui/counter")
      {:ok, lvn, _} = live(conn, "/ui/lvn")

      for view <- [counter, lvn] do
        send(view.pid, {:set, 3})
        send(view.pid, {:disable, "dec"})
      end

      assert app_html(render(lvn)) == app_html(render(counter))
      expected = ~s(<div class="lvn-app">) <> expected_html(3, MapSet.new(["dec"])) <> "</div>"
      assert app_html(render(counter)) == app_html(expected)
    end

    test "an update changes the count and keeps the buttons in place", %{conn: conn} do
      {:ok, view, html} = live(conn, "/ui/counter")
      before = ids(html, "button")

      send(view.pid, {:set, 5})
      html = render(view)

      assert html |> app_node() |> Floki.find("#count") |> Floki.text() == "5"
      assert length(Floki.find(app_node(html), "#inc")) == 1
      assert length(Floki.find(app_node(html), "#dec")) == 1
      assert ids(html, "button") == before
      assert before == ["dec", "inc"]
      assert app_html(html) == expected_html(5)
    end

    test "text from assigns reaches the browser escaped, not as markup", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/counter")

      send(view.pid, {:set, ~s[<script>alert("x")</script>]})
      html = render(view)

      assert html |> app_node() |> Floki.find("script") == []

      assert html |> app_node() |> Floki.find("#count") |> Floki.text() ==
               ~s[<script>alert("x")</script>]

      body = CounterAppLive.render(%{__changed__: nil, count: "<b>", disabled: MapSet.new()})
      body = body |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary()
      assert body =~ "&lt;b&gt;"
      refute body =~ "<b>"
    end

    test "the rendered value is a %Phoenix.LiveView.Rendered{} with one wrapper" do
      assigns = %{__changed__: nil, count: 2, disabled: MapSet.new()}
      rendered = CounterAppLive.render(assigns)

      assert %Phoenix.LiveView.Rendered{} = rendered

      assert rendered |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary() ==
               ~s(<div class="lvn-app">) <> expected_html(2) <> "</div>" <> @environment_element
    end

    test "a widget_tree/1 result that is not a tree raises ArgumentError" do
      defmodule NotATreeLive do
        use Phoenix.LiveView
        use LiveViewNative.UI.App

        def widget_tree(_assigns), do: :nope
      end

      error = assert_raise ArgumentError, fn -> NotATreeLive.render(%{__changed__: nil}) end
      assert error.message =~ "widget_tree/1 must return a %LiveViewNative.UI.Widget{}"
      assert error.message =~ ":nope"
    end
  end

  describe "options" do
    test "the default :widgets is Widgets.core/0 and :title is stored" do
      assert CounterAppLive.__lvn_ui_app__() == %{
               widgets: LiveViewNative.UI.Widgets.core(),
               title: "Counter"
             }
    end

    test "an unknown option raises ArgumentError" do
      run =
        compile("""
        defmodule MODULE do
          use Phoenix.LiveView
          use LiveViewNative.UI.App, foo: 1
          def widget_tree(_), do: nil
        end
        """)

      error = assert_raise ArgumentError, run
      assert error.message =~ "unknown option :foo"
      assert error.message =~ "[:widgets, :title]"
    end

    test "a :widgets item that is not a widget definition raises ArgumentError" do
      run =
        compile("""
        defmodule MODULE do
          use Phoenix.LiveView
          use LiveViewNative.UI.App, widgets: [String]
          def widget_tree(_), do: nil
        end
        """)

      error = assert_raise ArgumentError, run
      assert error.message =~ "String in :widgets is not a widget definition"
    end

    test "two :widgets items with the same type raise ArgumentError" do
      run =
        compile("""
        defmodule MODULE do
          use Phoenix.LiveView

          use LiveViewNative.UI.App,
            widgets: [LiveViewNative.UI.Widgets.Button, LiveViewNative.UI.TestWidgets.Button]

          def widget_tree(_), do: nil
        end
        """)

      error = assert_raise ArgumentError, run
      assert error.message =~ "LiveViewNative.UI.Widgets.Button"
      assert error.message =~ "LiveViewNative.UI.TestWidgets.Button"
      assert error.message =~ ~s(both define type "Button")
    end

    test "a :widgets type that HTMLRenderer cannot render raises ArgumentError" do
      run =
        compile("""
        defmodule MODULE do
          use Phoenix.LiveView
          use LiveViewNative.UI.App, widgets: [LiveViewNative.UI.TestWidgets.Bag]
          def widget_tree(_), do: nil
        end
        """)

      # "Divider" was used here until R-032 made it a core widget.
      error = assert_raise ArgumentError, run
      assert error.message =~ ~s(declares type "Bag")
      assert error.message =~ "HTMLRenderer renders only"
    end

    test "a blank :title raises ArgumentError" do
      run =
        compile("""
        defmodule MODULE do
          use Phoenix.LiveView
          use LiveViewNative.UI.App, title: "  "
          def widget_tree(_), do: nil
        end
        """)

      error = assert_raise ArgumentError, run
      assert error.message =~ ":title to be non-blank text"
      assert error.message =~ "2.4.2"
    end

    test "a :widgets value that is not a literal list raises ArgumentError" do
      run =
        compile("""
        defmodule MODULE do
          use Phoenix.LiveView
          use LiveViewNative.UI.App, widgets: LiveViewNative.UI.Widgets.Button
          def widget_tree(_), do: nil
        end
        """)

      error = assert_raise ArgumentError, run
      assert error.message =~ ":widgets to be a literal list"
    end

    test "a :title that is not text raises ArgumentError" do
      run =
        compile("""
        defmodule MODULE do
          use Phoenix.LiveView
          use LiveViewNative.UI.App, title: :counter
          def widget_tree(_), do: nil
        end
        """)

      error = assert_raise ArgumentError, run
      assert error.message =~ ":title to be non-blank text"
      assert error.message =~ ":counter"
    end

    test "options that are not a keyword list raise ArgumentError" do
      run =
        compile("""
        defmodule MODULE do
          use Phoenix.LiveView
          use LiveViewNative.UI.App, [:title]
          def widget_tree(_), do: nil
        end
        """)

      error = assert_raise ArgumentError, run
      assert error.message =~ "expects a keyword list of options"
    end

    test "use without use Phoenix.LiveView first raises ArgumentError" do
      run =
        compile("""
        defmodule MODULE do
          use LiveViewNative.UI.App
          def widget_tree(_), do: nil
        end
        """)

      error = assert_raise ArgumentError, run
      assert error.message =~ "must come after use Phoenix.LiveView"
    end

    test "a module that also defines render/1 raises CompileError" do
      run =
        compile("""
        defmodule MODULE do
          use Phoenix.LiveView
          use LiveViewNative.UI.App
          def widget_tree(_), do: nil
          def render(assigns), do: ~H"<p>hi</p>"
        end
        """)

      error = assert_raise CompileError, run
      assert Exception.message(error) =~ "implement widget_tree/1 instead of render/1"
    end
  end

  describe "errors" do
    test "a :widgets list that leaves out a type gives :unknown_widget_type" do
      error = assert_raise RenderError, fn -> LimitedAppLive.render(%{__changed__: nil}) end

      assert error.module == LimitedAppLive
      assert Enum.any?(error.errors, &(&1.reason == :unknown_widget_type))
      assert error.message =~ "LimitedAppLive.widget_tree/1 returned an invalid widget tree"
    end

    test "mounting /ui/broken in its broken state raises RenderError", %{conn: conn} do
      error =
        try do
          live(conn, "/ui/broken?broken=1")
          flunk("expected the mount to raise")
        rescue
          e -> unwrap(e)
        end

      assert %RenderError{module: LiveViewNativeTest.UI.BrokenAppLive} = error
      assert [%{reason: :blank_label, path: [0]} = renderer_error] = error.errors
      assert error.message =~ renderer_error.message
      assert error.message =~ "(1 error)"
    end

    @tag :capture_log
    test "a connected LiveView that turns broken exits with RenderError", %{conn: conn} do
      Process.flag(:trap_exit, true)
      {:ok, view, _html} = live(conn, "/ui/broken")
      ref = Process.monitor(view.pid)

      send(view.pid, :break)

      assert_receive {:DOWN, ^ref, :process, _pid, {%RenderError{} = error, _stack}}
      assert [%{reason: :blank_label, path: [0]}] = error.errors
    end

    test "the message lists every error" do
      errors = [%{message: "first problem"}, %{message: "second problem"}]
      error = RenderError.exception(module: SomeLive, errors: errors)

      assert error.message ==
               "SomeLive.widget_tree/1 returned an invalid widget tree (2 errors):\n" <>
                 "  * first problem\n  * second problem"

      assert error.errors == errors
    end
  end

  describe "events" do
    defp count(view) do
      view |> render() |> app_node() |> Floki.find("#count") |> Floki.text()
    end

    defp observe(view) do
      send(view.pid, {:observe, self()})
      # A render round trip makes sure the message was handled.
      render(view)
      :ok
    end

    for path <- ["/ui/counter", "/ui/lvn"] do
      @path path

      test "#{path}: clicking #inc then #dec changes the count", %{conn: conn} do
        {:ok, view, _html} = live(conn, @path)
        assert count(view) == "0"

        view |> element("#inc") |> render_click()
        assert count(view) == "1"

        view |> element("#dec") |> render_click()
        assert count(view) == "0"
      end

      test "#{path}: handle_event/3 receives a %LiveViewNative.UI.Event{}", %{conn: conn} do
        {:ok, view, _html} = live(conn, @path)
        observe(view)

        view |> element("#inc") |> render_click()

        assert_receive {:lvn_event, "inc",
                        %LiveViewNative.UI.Event{
                          event: :on_press,
                          widget_id: "inc",
                          widget_type: "Button",
                          value: nil
                        }}
      end

      test "#{path}: a disabled button has no phx-click, and works again once enabled",
           %{conn: conn} do
        {:ok, view, _html} = live(conn, @path)

        assert has_element?(view, "#inc[phx-click]")
        send(view.pid, {:disable, "inc"})
        assert has_element?(view, "#inc[disabled]")
        refute has_element?(view, "#inc[phx-click]")

        send(view.pid, {:enable, "inc"})
        assert has_element?(view, "#inc[phx-click]")
        view |> element("#inc") |> render_click()
        assert count(view) == "1"
      end

      test "#{path}: an unknown widget is ignored with one warning", %{conn: conn} do
        {:ok, view, _html} = live(conn, @path)
        observe(view)

        log =
          ExUnit.CaptureLog.capture_log(fn ->
            render_click(view, "inc", %{"lvn_widget" => "nope", "lvn_event" => "on_press"})
          end)

        assert Process.alive?(view.pid)
        assert count(view) == "0"
        refute_received {:lvn_event, _, _}
        assert length(Regex.scan(~r/ignored a widget event/, log)) == 1
        assert log =~ ":unknown_widget"
        assert log =~ ~s("nope")
      end

      test "#{path}: a click on a disabled button sent directly is ignored", %{conn: conn} do
        {:ok, view, _html} = live(conn, @path)
        observe(view)
        send(view.pid, {:disable, "inc"})
        render(view)

        log =
          ExUnit.CaptureLog.capture_log(fn ->
            render_click(view, "inc", %{"lvn_widget" => "inc", "lvn_event" => "on_press"})
          end)

        assert Process.alive?(view.pid)
        assert count(view) == "0"
        refute_received {:lvn_event, _, _}
        assert length(Regex.scan(~r/ignored a widget event/, log)) == 1
        assert log =~ ":disabled"
      end

      test "#{path}: a handler name that does not match the widget is ignored", %{conn: conn} do
        {:ok, view, _html} = live(conn, @path)
        observe(view)

        log =
          ExUnit.CaptureLog.capture_log(fn ->
            render_click(view, "dec", %{"lvn_widget" => "inc", "lvn_event" => "on_press"})
          end)

        assert Process.alive?(view.pid)
        assert count(view) == "0"
        refute_received {:lvn_event, _, _}
        assert log =~ ":unbound_event"
      end

      test "#{path}: the warning never contains the event value", %{conn: conn} do
        {:ok, view, _html} = live(conn, @path)

        # Only warnings: LiveView's own debug log prints all params.
        log =
          ExUnit.CaptureLog.capture_log([level: :warning], fn ->
            render_click(view, "inc", %{
              "lvn_widget" => "nope",
              "lvn_event" => "on_press",
              "value" => "secret-typed-text"
            })
          end)

        assert log =~ "ignored a widget event"
        refute log =~ "secret-typed-text"
      end

      test "#{path}: an ordinary event reaches handle_event/3 with raw params", %{conn: conn} do
        {:ok, view, _html} = live(conn, @path)
        observe(view)

        render_click(view, "other", %{})
        assert_receive {:raw_event, "other", %{}}

        render_click(view, "other", %{"x" => "1"})
        assert_receive {:raw_event, "other", %{"x" => "1"}}
      end

      test "#{path}: a {:reply, map, socket} reaches the client", %{conn: conn} do
        {:ok, view, _html} = live(conn, @path)
        send(view.pid, :show_reply)
        assert has_element?(view, "#reply[phx-click=reply]")

        render_hook(view, "reply", %{"lvn_widget" => "reply", "lvn_event" => "on_press"})
        assert_reply(view, %{ok: true})
      end

      test "#{path}: the pressed button is patched in place, so focus stays (2.4.3)",
           %{conn: conn} do
        {:ok, view, html} = live(conn, @path)
        before = ids(html, "[id]")

        html = view |> element("#inc") |> render_click()
        assert html =~ ~s(<button id="inc")
        assert render(view) =~ ~s(<button id="inc")
        assert ids(render(view), "[id]") == before
      end
    end

    test "both screens render the same bound HTML", %{conn: conn} do
      {:ok, _view, counter} = live(conn, "/ui/counter")
      {:ok, _view, lvn} = live(conn, "/ui/lvn")

      assert app_html(lvn) == app_html(counter)
    end
  end

  describe "events: accessibility" do
    test "a bound button stays a native button named by its label (1.3.1, 4.1.2, 2.5.3)",
         %{conn: conn} do
      {:ok, _view, html} = live(conn, "/ui/counter")
      node = app_node(html)

      assert [{"button", attrs, _}] = Floki.find(node, "#inc")
      assert {"type", "button"} in attrs
      assert {"phx-click", "inc"} in attrs
      assert Floki.text(Floki.find(node, "#inc")) == "+"
      assert Floki.text(Floki.find(node, "#dec")) == "-"

      names = attribute_names(html)
      refute "role" in names
      refute "aria-label" in names
      refute Enum.any?(names, &String.starts_with?(&1, "aria-"))
    end

    test "binding adds no tabindex, key, pointer-down or hotkey attribute (2.1.1, 2.1.2, 2.5.2, 2.1.4)",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/counter")
      view |> element("#inc") |> render_click()
      names = attribute_names(render(view))

      for name <-
            ~w(tabindex onclick phx-keydown phx-keyup phx-key phx-window-keydown phx-window-keyup
               phx-mousedown phx-pointerdown phx-touchstart accesskey aria-keyshortcuts) do
        refute name in names, name
      end

      assert ids(render(view), "button") == ["dec", "inc"]
    end

    test "a disabled button is exposed as disabled and emits no phx attribute (4.1.2)",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/counter")
      send(view.pid, {:disable, "inc"})
      html = render(view)

      assert [{"button", attrs, _}] = html |> app_node() |> Floki.find("#inc")
      assert List.keymember?(attrs, "disabled", 0)
      refute Enum.any?(attrs, fn {name, _} -> String.starts_with?(name, "phx-") end)
    end
  end

  describe "hotkeys" do
    alias LiveViewNative.UI.Event

    alias LiveViewNativeTest.UI.{
      BadKeymapAppLive,
      HotkeyAppLive,
      NilKeymapAppLive
    }

    @hotkey_static_opts [
      at: "/live_view_native_ui",
      from: {:live_view_native, "priv/static"},
      only: ~w(live_view_native_ui.css live_view_native_ui.js)
    ]

    defp hotkey_params(hotkey) do
      %{"lvn_widget" => "save", "lvn_event" => "on_press", "lvn_hotkey" => hotkey}
    end

    defp hotkey_view(conn) do
      {:ok, view, _html} = live(conn, "/ui/hotkeys")
      observe(view)
      view
    end

    defp save_button(view) do
      assert [{"button", attrs, _} = node] = view |> render() |> app_node() |> Floki.find("#save")
      {attrs, node}
    end

    defp warnings(fun), do: ExUnit.CaptureLog.capture_log([level: :warning], fun)

    test "an app without keymap/1 keeps the one-attribute wrapper", %{conn: conn} do
      {:ok, _view, html} = live(conn, "/ui/counter")
      assert {"div", [{"class", "lvn-app"}], _} = app_node(html)
      refute CounterAppLive.__lvn_ui_has_keymap__()
    end

    test "a keymap/1 that returns nil renders like an app without hotkeys" do
      assert NilKeymapAppLive.__lvn_ui_has_keymap__()

      html =
        NilKeymapAppLive.render(%{__changed__: nil})
        |> Phoenix.HTML.Safe.to_iodata()
        |> IO.iodata_to_binary()

      assert html ==
               ~s(<div class="lvn-app"><div class="lvn-column"><button id="ok" ) <>
                 ~s(class="lvn-button lvn-button--filled" type="button" phx-click="ok" ) <>
                 ~s(phx-value-lvn_widget="ok" phx-value-lvn_event="on_press">OK</button></div></div>) <>
                 @environment_element
    end

    test "HotkeyAppLive renders the hook wrapper with id and phx-hook", %{conn: conn} do
      {:ok, view, html} = live(conn, "/ui/hotkeys")

      assert {"div", [{"class", "lvn-app"}, {"id", "lvn-app"}, {"phx-hook", "LvnHotkeys"}], _} =
               app_node(html)

      assert {"div", [{"class", "lvn-app"}, {"id", "lvn-app"}, {"phx-hook", "LvnHotkeys"}], _} =
               app_node(render(view))
    end

    test "the button exposes aria-keyshortcuts and the hint", %{conn: conn} do
      {:ok, _view, html} = live(conn, "/ui/hotkeys")

      {:ok, expected} =
        HTMLRenderer.render(HotkeyAppLive.widget_tree(%{button_disabled: false}),
          keymap: HotkeyAppLive.default_keymap()
        )

      assert app_html(html) == HTMLRenderer.html(expected)

      assert [{"button", attrs, _}] = html |> app_node() |> Floki.find("#save")
      assert {"aria-keyshortcuts", "Control+S"} in attrs
      assert html |> app_node() |> Floki.find("#save kbd.lvn-hotkey") |> Floki.text() == "Ctrl+S"
    end

    test "a hotkey message calls handle_event/3 with the same %Event{} as a click (2.1.1)",
         %{conn: conn} do
      view = hotkey_view(conn)

      render_hook(view, "save", hotkey_params("Control+S"))

      assert_receive {:lvn_event, "save",
                      %Event{
                        event: :on_press,
                        widget_id: "save",
                        widget_type: "Button",
                        value: nil
                      } =
                        from_hotkey}

      refute_received {:lvn_event, _, _}

      view |> element("#save") |> render_click()
      assert_receive {:lvn_event, "save", from_click}
      assert from_click == from_hotkey
    end

    test "a hotkey that does not belong to the action is rejected as :stale_hotkey (2.1.4)",
         %{conn: conn} do
      view = hotkey_view(conn)

      log = warnings(fn -> render_hook(view, "save", hotkey_params("Control+O")) end)

      assert Process.alive?(view.pid)
      refute_received {:lvn_event, _, _}
      assert length(Regex.scan(~r/ignored a widget event/, log)) == 1
      assert log =~ ":stale_hotkey"
      refute log =~ "Control+O"
    end

    test "after a remap, the old hotkey is rejected and the new one works (2.1.4)",
         %{conn: conn} do
      view = hotkey_view(conn)
      send(view.pid, {:remap, :save, "Ctrl+Shift+S"})

      {attrs, node} = save_button(view)
      assert {"aria-keyshortcuts", "Control+Shift+S"} in attrs
      assert node |> Floki.find("kbd") |> Floki.text() == "Ctrl+Shift+S"

      for stale <- ["Control+S", "Control+O"] do
        log = warnings(fn -> render_hook(view, "save", hotkey_params(stale)) end)
        assert length(Regex.scan(~r/ignored a widget event/, log)) == 1
        assert log =~ ":stale_hotkey"
        refute log =~ stale
        refute_received {:lvn_event, _, _}
      end

      assert Process.alive?(view.pid)

      render_hook(view, "save", hotkey_params("Control+Shift+S"))
      assert_receive {:lvn_event, "save", %Event{event: :on_press}}
    end

    test "after the hotkey is turned off, it is rejected and the markup has none (2.1.4)",
         %{conn: conn} do
      view = hotkey_view(conn)
      send(view.pid, {:disable_hotkey, :save})

      {attrs, node} = save_button(view)
      refute List.keymember?(attrs, "aria-keyshortcuts", 0)
      assert Floki.find(node, "kbd") == []
      assert {"phx-click", "save"} in attrs

      log = warnings(fn -> render_hook(view, "save", hotkey_params("Control+S")) end)
      assert length(Regex.scan(~r/ignored a widget event/, log)) == 1
      assert log =~ ":stale_hotkey"
      refute log =~ "Control+S"
      refute_received {:lvn_event, _, _}
      assert Process.alive?(view.pid)

      # A click still works: turning a hotkey off never disables the button.
      view |> element("#save") |> render_click()
      assert_receive {:lvn_event, "save", %Event{}}
    end

    test "a hotkey value that is not text is rejected as :stale_hotkey", %{conn: conn} do
      view = hotkey_view(conn)

      log = warnings(fn -> render_hook(view, "save", hotkey_params(%{"x" => 1})) end)
      assert log =~ ":stale_hotkey"
      refute_received {:lvn_event, _, _}
    end

    for {name, message} <- [
          {"a disabled action", {:set_enabled, :save, false}},
          {"a disabled button", {:disable_button, true}}
        ] do
      @message message

      test "a hotkey for #{name} is rejected as :disabled and the hotkey stays shown (4.1.2)",
           %{conn: conn} do
        view = hotkey_view(conn)
        send(view.pid, @message)

        {attrs, node} = save_button(view)
        assert List.keymember?(attrs, "disabled", 0)
        assert {"aria-keyshortcuts", "Control+S"} in attrs
        assert node |> Floki.find("kbd") |> Floki.text() == "Ctrl+S"
        refute Enum.any?(attrs, fn {attr, _} -> String.starts_with?(attr, "phx-") end)

        log = warnings(fn -> render_hook(view, "save", hotkey_params("Control+S")) end)
        assert length(Regex.scan(~r/ignored a widget event/, log)) == 1
        assert log =~ ":disabled"
        refute_received {:lvn_event, _, _}
        assert Process.alive?(view.pid)
      end
    end

    test "a keymap/1 result that is not a keymap raises ArgumentError" do
      error =
        assert_raise ArgumentError, fn -> BadKeymapAppLive.render(%{__changed__: nil}) end

      assert error.message =~ "BadKeymapAppLive.keymap/1 must return"
      assert error.message =~ ":bad"
    end

    test "the markup adds no tabindex, accesskey or other key attribute (2.4.3)", %{conn: conn} do
      {:ok, _view, html} = live(conn, "/ui/hotkeys")
      names = attribute_names(html)

      for name <-
            ~w(tabindex accesskey role aria-label onkeydown phx-keydown phx-keyup phx-window-keydown phx-window-keyup) do
        refute name in names, name
      end

      assert names |> Enum.filter(&String.starts_with?(&1, "aria-")) |> Enum.sort() ==
               ["aria-hidden", "aria-keyshortcuts"]

      # Document order is the tree's pre-order; the wrapper's own id comes first.
      assert ids(html, "[id]") == ["lvn-app", "title", "save"]
    end

    test "the accessible name of the button is its label (4.1.2, 2.5.3)", %{conn: conn} do
      {:ok, _view, html} = live(conn, "/ui/hotkeys")

      name =
        html
        |> app_node()
        |> Floki.find("#save")
        |> Floki.filter_out("[aria-hidden=true]")
        |> Floki.text()

      assert name == "Save"
    end

    test "Plug.Static with the documented options serves the hook byte for byte" do
      for file <- ~w(live_view_native_ui.js live_view_native_ui.css) do
        conn =
          Plug.Test.conn(:get, "/live_view_native_ui/#{file}")
          |> Plug.Static.call(Plug.Static.init(@hotkey_static_opts))

        assert conn.status == 200, file

        assert conn.resp_body ==
                 File.read!(Application.app_dir(:live_view_native, "priv/static/#{file}"))
      end
    end
  end

  describe "stylesheet" do
    test "stylesheet/1 links the default path" do
      assert render_component(&App.stylesheet/1, %{}) ==
               ~s(<link rel="stylesheet" href="/live_view_native_ui/live_view_native_ui.css">)
    end

    test "stylesheet/1 escapes a custom href" do
      assert render_component(&App.stylesheet/1, %{href: ~s(/a"b<c)}) ==
               ~s(<link rel="stylesheet" href="/a&quot;b&lt;c">)
    end

    test "Plug.Static with the documented options serves the stylesheet byte for byte" do
      conn =
        Plug.Test.conn(:get, "/live_view_native_ui/live_view_native_ui.css")
        |> Plug.Static.call(Plug.Static.init(@static_opts))

      assert conn.status == 200
      assert conn.resp_body == File.read!(HTMLRenderer.stylesheet_path())
    end
  end

  describe "accessibility" do
    test "role, name and state (1.3.1, 4.1.2)", %{conn: conn} do
      {:ok, view, html} = live(conn, "/ui/counter")

      assert [{"button", attrs, _}] = html |> app_node() |> Floki.find("#inc")
      assert {"type", "button"} in attrs
      assert html |> app_node() |> Floki.find("#inc") |> Floki.text() == "+"
      assert html |> app_node() |> Floki.find("#inc[disabled]") == []

      send(view.pid, {:disable, "inc"})
      html = render(view)
      assert [{"button", _, _}] = html |> app_node() |> Floki.find("#inc[disabled]")
      assert html |> app_node() |> Floki.find("#dec[disabled]") == []

      send(view.pid, {:enable, "inc"})
      html = render(view)
      assert html |> app_node() |> Floki.find("#inc[disabled]") == []

      assert {"div", [{"class", "lvn-app"}], _} = app_node(html)

      names = attribute_names(html)
      refute "role" in names
      refute "tabindex" in names
      refute Enum.any?(names, &String.starts_with?(&1, "aria-"))
    end

    test "value (4.1.2, 1.3.1)", %{conn: conn} do
      {:ok, view, html} = live(conn, "/ui/counter")
      assert html |> app_node() |> Floki.find("#count") |> Floki.text() == "0"

      for n <- [1, 42, -3, 0] do
        send(view.pid, {:set, n})
        html = render(view)

        assert [{"span", attrs, _}] = html |> app_node() |> Floki.find("#count")
        assert html |> app_node() |> Floki.find("#count") |> Floki.text() == to_string(n)
        refute Enum.any?(attrs, fn {_name, value} -> value == to_string(n) end)
      end
    end

    test "keyboard and focus order (2.1.1, 2.1.2, 2.4.3)", %{conn: conn} do
      {:ok, _view, html} = live(conn, "/ui/counter")
      node = app_node(html)

      for {tag, attrs, _} <- Floki.find(node, "#dec, #inc") do
        assert tag == "button"
        assert {"type", "button"} in attrs
      end

      names = attribute_names(html)

      for handler <-
            ~w(tabindex phx-keydown phx-keyup phx-window-keydown phx-window-keyup onkeydown onkeyup onkeypress) do
        refute handler in names
      end

      assert ids(html, "button") == ["dec", "inc"]
    end

    test "focus is kept across updates by stable ids (2.4.3)", %{conn: conn} do
      {:ok, view, html} = live(conn, "/ui/counter")
      before = ids(html, "[id]")
      assert before == ["count", "dec", "inc"]

      send(view.pid, {:set, 7})
      assert ids(render(view), "[id]") == before

      send(view.pid, {:disable, "dec"})
      assert ids(render(view), "[id]") == before

      send(view.pid, {:enable, "dec"})
      assert ids(render(view), "[id]") == before
    end

    test "page titled (2.4.2)", %{conn: conn} do
      {:ok, view, _html} = live(with_layout(conn), "/ui/counter")
      assert page_title(view) == "Counter"

      {:ok, view, _html} = live(with_layout(conn), "/ui/lvn")
      assert page_title(view) == "Counter (LVN)"

      body = conn |> with_layout() |> get("/ui/counter") |> html_response(200)
      assert body =~ "<title>Counter</title>"
    end

    test "focus visible, contrast, resize and reflow (2.4.7, 1.4.3, 1.4.11, 1.4.4, 1.4.10)",
         %{conn: conn} do
      {:ok, _view, html} = live(conn, "/ui/counter")
      {"div", attrs, _} = app_node(html)
      refute List.keymember?(attrs, "style", 0)

      assert render_component(&App.stylesheet/1, %{}) =~
               ~s(href="/live_view_native_ui/live_view_native_ui.css")

      conn =
        Plug.Test.conn(:get, "/live_view_native_ui/live_view_native_ui.css")
        |> Plug.Static.call(Plug.Static.init(@static_opts))

      assert conn.status == 200
      assert conn.resp_body == File.read!(HTMLRenderer.stylesheet_path())
    end

    test "hotkeys (2.1.4) are not applicable: no accesskey or aria-keyshortcuts", %{conn: conn} do
      {:ok, _view, html} = live(conn, "/ui/counter")
      names = attribute_names(html)

      refute "accesskey" in names
      refute "aria-keyshortcuts" in names
    end

    test "status messages (4.1.3) are not applicable: no live regions", %{conn: conn} do
      {:ok, _view, html} = live(conn, "/ui/counter")
      node = app_node(html)

      refute "aria-live" in attribute_names(html)
      assert Floki.find(node, "[role=status]") == []
    end
  end

  describe "scrolling lists (R-022)" do
    alias LiveViewNativeTest.UI.{StreamListLive, StreamMissingLive, StreamNoListItemLive}

    defp to_html(rendered), do: rendered |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary()

    defp stream_assigns(items) do
      # `stream/4` attaches an after-render hook, so the socket needs a
      # lifecycle, as a mounted LiveView's socket has.
      private = %{lifecycle: %Phoenix.LiveView.Lifecycle{}, live_temp: %{}}

      %Phoenix.LiveView.Socket{private: private}
      |> Phoenix.LiveView.stream(:notes, items)
      |> Map.fetch!(:assigns)
      |> Map.put(:__changed__, nil)
    end

    test "an app without stream lists renders exactly as before (the plain template)" do
      assigns = %{__changed__: nil, count: 2, disabled: MapSet.new()}
      rendered = CounterAppLive.render(assigns)

      assert to_html(rendered) ==
               ~s(<div class="lvn-app">) <> expected_html(2) <> "</div>" <> @environment_element

      # The one literal template of the plain path: one dynamic, the HTML,
      # then the reporting element of the LvnEnvironment hook (R-093).
      assert rendered.static == [~s(<div class="lvn-app">), "</div>" <> @environment_element]
    end

    test "an app with a static ListView takes the plain path too" do
      tree =
        LiveViewNative.UI.Widget.new("ListView", [id: "notes", label: "Notes"], [
          LiveViewNative.UI.Widget.new("Text", [id: "a"], ["A"])
        ])

      {:ok, state} = HTMLRenderer.render(tree, [])
      assert HTMLRenderer.__segments__(state) == [HTMLRenderer.html(state)]
    end

    test "a stream-mode ListView renders its stream items into the stream container" do
      html =
        [StreamListLive.note(1, "Milk"), StreamListLive.note(2, "Bread")]
        |> stream_assigns()
        |> StreamListLive.render()
        |> to_html()

      {:ok, doc} = Floki.parse_document(html)
      assert [list] = Floki.find(doc, ~s(div.lvn-app ul#notes[phx-update="stream"]))

      assert list |> Floki.find("li") |> Enum.flat_map(&Floki.attribute(&1, "id")) ==
               ["notes-1", "notes-2"]

      assert Floki.find(doc, ~s(div#scroll[role="group"] > ul#notes)) != []
    end

    test "a missing stream raises RenderError naming the list id and what to add" do
      error =
        assert_raise RenderError, fn ->
          StreamMissingLive.render(%{__changed__: nil, streams: %{}})
        end

      assert [%{reason: :unknown_stream, id: "notes"}] = error.errors
      assert error.message =~ ~s(ListView "notes" reads stream "notes")
      assert error.message =~ "call stream(socket, :notes, items) in mount/3"
    end

    test "assigns without any streams also raise :unknown_stream" do
      error = assert_raise RenderError, fn -> StreamMissingLive.render(%{__changed__: nil}) end
      assert [%{reason: :unknown_stream}] = error.errors
    end

    test "an app without list_item/3 raises RenderError naming the list id" do
      error =
        assert_raise RenderError, fn ->
          StreamNoListItemLive.render(stream_assigns([%{id: 1, title: "Milk"}]))
        end

      assert [%{reason: :missing_list_item, id: "notes"}] = error.errors
      assert error.message =~ ~s(ListView "notes")
      assert error.message =~ "define list_item/3 in"
    end

    test "a list_item/3 result that is not a widget raises :invalid_list_item" do
      error =
        assert_raise RenderError, fn ->
          LiveViewNativeTest.UI.StreamBadItemLive.render(stream_assigns([%{id: 1, title: "M"}]))
          |> to_html()
        end

      assert [%{reason: :invalid_list_item, id: "notes"}, %{reason: :not_a_widget}] =
               error.errors

      assert error.message =~ ~s(ListView "notes")
    end

    test "a stream list in a ScreenHost raises :stream_in_screen", %{conn: conn} do
      error =
        try do
          live(conn, "/ui/list-stream/screen")
          flunk("expected the mount to raise")
        rescue
          e -> unwrap(e)
        end

      assert %RenderError{errors: [%{reason: :stream_in_screen, id: "notes"}]} = error
      assert error.message =~ ~s(ListView "notes")
    end

    test "a hand-built on_select message for a non-ListView widget is rejected",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/counter")
      send(view.pid, {:observe, self()})

      log =
        ExUnit.CaptureLog.capture_log([level: :warning], fn ->
          render_click(view, "inc", %{
            "lvn_widget" => "inc",
            "lvn_event" => "on_select",
            "value" => "x"
          })

          render_click(view, "inc", %{
            "lvn_widget" => "nope",
            "lvn_event" => "on_select",
            "value" => "x"
          })
        end)

      assert Process.alive?(view.pid)
      refute_received {:lvn_event, _, _}
      assert log =~ ":unbound_event"
      assert log =~ ":unknown_widget"
    end

    test "an on_select message for the ListView is decoded with the item id as value",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/list-stream")
      send(view.pid, {:observe, self()})

      render_click(view, "open", %{
        "lvn_widget" => "notes",
        "lvn_event" => "on_select",
        "value" => "notes-2"
      })

      assert_receive {:lvn_event, "open",
                      %LiveViewNative.UI.Event{event: :on_select, value: "notes-2"}}
    end
  end

  describe "themes (R-029)" do
    use LiveViewNative.UI.Test

    alias LiveViewNative.UI.Theme
    alias LiveViewNativeTest.UI.{StreamListLive, ThemeAppLive}

    defp opening_tag(html) do
      [tag] = Regex.run(~r/<div class="lvn-app"[^>]*>/, html)
      tag
    end

    defp control_ids(html) do
      html
      |> app_node()
      |> Floki.find("button, input")
      |> Enum.flat_map(&Floki.attribute(&1, "id"))
    end

    test "an lvn_theme with brightness: :dark puts its attributes on the wrapper", %{conn: conn} do
      {:ok, view, _html} = live_isolated(conn, ThemeAppLive)
      html = render(view)

      assert opening_tag(html) ==
               ~s(<div class="lvn-app" id="lvn-app" phx-hook="LvnHotkeys" ) <>
                 ~s(style="--lvn-space-m:1.25rem" data-lvn-brightness="dark">)

      # The nested Theme widget writes the brightness in effect above it.
      [theme] = html |> app_node() |> Floki.find("div.lvn-theme")
      assert Floki.attribute(theme, "data-lvn-brightness") == ["dark"]
      assert Floki.attribute(theme, "style") == ["--lvn-light-color-primary:#00507a"]

      # The content is the HTMLRenderer output for the same theme.
      {:ok, state} =
        HTMLRenderer.render(ThemeAppLive.widget_tree(%{dark: true}),
          keymap: ThemeAppLive.default_keymap(),
          theme: ThemeAppLive.theme(:dark)
        )

      # Serialized the same way as `app_html/1`, which writes bare boolean
      # attributes as `checked="checked"`.
      assert app_html(html) ==
               state |> HTMLRenderer.html() |> Floki.parse_fragment!() |> Floki.raw_html()
    end

    test "assigning a new theme in handle_event updates the wrapper and keeps element ids",
         %{conn: conn} do
      {:ok, view, _html} = live_isolated(conn, ThemeAppLive)
      before = render(view)

      toggle(view, "dark-mode")
      after_toggle = render(view)

      assert opening_tag(after_toggle) =~ ~s(data-lvn-brightness="light")
      refute opening_tag(after_toggle) =~ ~s(data-lvn-brightness="dark")

      [theme] = after_toggle |> app_node() |> Floki.find("div.lvn-theme")
      assert Floki.attribute(theme, "data-lvn-brightness") == ["light"]

      # The same elements, with the same ids, in the same order: LiveView
      # patches them in place, so the focused element keeps its id.
      assert control_ids(after_toggle) == control_ids(before)
      assert control_ids(after_toggle) == ["dark-mode", "save"]
      assert after_toggle |> app_node() |> Floki.find("input#dark-mode[checked]") == []

      toggle(view, "dark-mode")
      assert opening_tag(render(view)) =~ ~s(data-lvn-brightness="dark")
    end

    test "the Switch that changes the theme keeps its hotkey (2.1.4)", %{conn: conn} do
      {:ok, view, _html} = live_isolated(conn, ThemeAppLive)
      doc = Floki.parse_fragment!(render(view))

      assert Floki.attribute(doc, "input#dark-mode", "aria-keyshortcuts") == ["Control+D"]
      assert render(view) =~ ~s(<kbd class="lvn-hotkey" aria-hidden="true">Ctrl+D</kbd>)
      assert_accessible(view)
    end

    test "a non-%Theme{} or invalid lvn_theme assign raises ArgumentError without its value" do
      keymap = ThemeAppLive.default_keymap()

      for bad <- [:dark, %{brightness: :dark}, "dark"] do
        error =
          assert_raise ArgumentError, ~r/the :lvn_theme assign must be nil or a/, fn ->
            App.__render__(ThemeAppLive, %{keymap: keymap, dark: true, lvn_theme: bad})
          end

        refute error.message =~ inspect(bad)
      end

      broken = put_in(Theme.default().colors.dark.text, "#123456")

      error =
        assert_raise ArgumentError, ~r/is not a valid LiveViewNative.UI.Theme/, fn ->
          App.__render__(ThemeAppLive, %{keymap: keymap, dark: true, lvn_theme: broken})
        end

      refute error.message =~ "#123456"
      assert error.message =~ "[:colors, :dark]"
    end

    test "a nil or absent lvn_theme is the default theme, with no extra attributes" do
      keymap = ThemeAppLive.default_keymap()

      for assigns <- [
            %{keymap: keymap, dark: true},
            %{keymap: keymap, dark: true, lvn_theme: nil}
          ] do
        html = ThemeAppLive |> App.__render__(assigns) |> to_html()
        assert opening_tag(html) == ~s(<div class="lvn-app" id="lvn-app" phx-hook="LvnHotkeys">)
      end
    end

    test "the stream path writes the theme attributes and checks item themes against the list's theme" do
      {:ok, dark} = Theme.new(brightness: :dark)

      html =
        [%{id: 1, title: "Milk"}]
        |> stream_assigns()
        |> Map.put(:lvn_theme, dark)
        |> StreamListLive.render()
        |> to_html()

      assert opening_tag(html) == ~s(<div class="lvn-app" data-lvn-brightness="dark">)
      assert html =~ "Milk"
    end
  end

  # R-064 (docs/adr/R-064.md, D7): the build target picks the hotkey
  # platform of rendering and of the :stale_hotkey check.
  describe "R-064 desktop hotkey platform" do
    alias LiveViewNativeTest.UI.HotkeyMenu

    setup do
      previous = Application.fetch_env(:live_view_native, :target)

      on_exit(fn ->
        case previous do
          {:ok, value} -> Application.put_env(:live_view_native, :target, value)
          :error -> Application.delete_env(:live_view_native, :target)
        end
      end)

      :ok
    end

    defp save_params(aria),
      do: %{"lvn_widget" => "save", "lvn_event" => "on_press", "lvn_hotkey" => aria}

    defp r064_calls(view, HotkeyMenu.AppLive), do: :sys.get_state(view.pid).socket.assigns.calls

    defp r064_calls(view, HotkeyMenu.HostLive) do
      assigns = :sys.get_state(view.pid).socket.assigns
      LiveViewNative.UI.ScreenHost.current_screen(assigns).assigns.calls
    end

    test "on :macos a Mod+S Button renders Meta+S and ⌘S in an App and a ScreenHost (4.1.2, 2.5.3)",
         %{conn: conn} do
      Application.put_env(:live_view_native, :target, :macos)

      for module <- [HotkeyMenu.AppLive, HotkeyMenu.HostLive] do
        {:ok, view, html} = live_isolated(conn, module)

        for html <- [html, render(view)] do
          assert [{"button", attrs, _} = button] = html |> app_node() |> Floki.find("#save")
          assert {"aria-keyshortcuts", "Meta+S"} in attrs

          assert Floki.raw_html(Floki.find(button, "kbd")) ==
                   ~s(<kbd class="lvn-hotkey" aria-hidden="true">⌘S</kbd>)

          # The accessible name is still the label only.
          assert button |> Floki.filter_out("[aria-hidden=true]") |> Floki.text() == "Save"
        end
      end
    end

    test "with the target unset, the same app renders the R-061 :web output", %{conn: conn} do
      Application.delete_env(:live_view_native, :target)

      for module <- [HotkeyMenu.AppLive, HotkeyMenu.HostLive] do
        {:ok, _view, html} = live_isolated(conn, module)
        assert [{"button", attrs, _} = button] = html |> app_node() |> Floki.find("#save")
        assert {"aria-keyshortcuts", "Control+S"} in attrs
        assert button |> Floki.find("kbd") |> Floki.text() == "Ctrl+S"
      end

      {:ok, _view, html} = live(conn, "/ui/hotkeys")

      {:ok, expected} =
        HTMLRenderer.render(
          LiveViewNativeTest.UI.HotkeyAppLive.widget_tree(%{button_disabled: false}),
          keymap: LiveViewNativeTest.UI.HotkeyAppLive.default_keymap()
        )

      assert app_html(html) == HTMLRenderer.html(expected)
    end

    test "on :macos, lvn_hotkey Meta+S runs the handler and Control+S is :stale_hotkey (2.1.4)",
         %{conn: conn} do
      Application.put_env(:live_view_native, :target, :macos)

      for module <- [HotkeyMenu.AppLive, HotkeyMenu.HostLive] do
        {:ok, view, _html} = live_isolated(conn, module)

        log =
          ExUnit.CaptureLog.capture_log([level: :warning], fn ->
            render_hook(view, "act", save_params("Control+S"))
          end)

        assert log =~ ":stale_hotkey"
        refute log =~ "Control+S"
        assert r064_calls(view, module) == 0

        render_hook(view, "act", save_params("Meta+S"))
        assert r064_calls(view, module) == 1
      end
    end

    test "on :web the R-061 behaviour is unchanged: Control+S runs, Meta+S is :stale_hotkey",
         %{conn: conn} do
      Application.put_env(:live_view_native, :target, :web)
      {:ok, view, _html} = live_isolated(conn, HotkeyMenu.AppLive)

      log =
        ExUnit.CaptureLog.capture_log([level: :warning], fn ->
          render_hook(view, "act", save_params("Meta+S"))
        end)

      assert log =~ ":stale_hotkey"
      render_hook(view, "act", save_params("Control+S"))
      assert r064_calls(view, HotkeyMenu.AppLive) == 1
    end

    test "screens, commands, widgets and examples never read the target" do
      files =
        Enum.flat_map(
          [
            "lib/live_view_native/ui/screen*",
            "lib/live_view_native/ui/command*",
            "lib/live_view_native/ui/widgets*"
          ],
          &Path.wildcard/1
        )

      assert files != []

      assert {"", 1} =
               System.cmd("grep", ["-rnE", "Target\\.(current|family)" | files ++ ["examples/"]])
    end
  end
end
