defmodule LiveViewNative.UI.CompositeTest do
  # Composite widgets (docs/adr/R-036.md): expansion, errors, the App,
  # streams, screens, the test helpers, accessibility through the core
  # widgets a composite builds, and the documented example. Not async: the
  # LiveViews run under the shared test endpoint.
  use ExUnit.Case, async: false
  use LiveViewNative.UI.Test

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import LiveViewNative.Component, only: [sigil_LVN: 2]

  alias LiveViewNative.UI.{
    Composite,
    Event,
    HTMLRenderer,
    Template,
    TestRenderer,
    Widget,
    WidgetDef,
    Widgets
  }

  alias LiveViewNative.UI.App.RenderError

  alias LiveViewNative.UI.TestComposites.{
    BadBuild,
    BadId,
    BrokenInside,
    Loop,
    Section,
    SettingRow,
    Spy,
    WifiSetting
  }

  alias LiveViewNativeTest.UI.{
    CompositeAppLive,
    CompositeHostLive,
    CompositeNestedHostLive,
    CompositeStreamLive
  }

  @endpoint LiveViewNativeTest.Endpoint

  @composites [SettingRow, Section, WifiSetting, BadBuild, Loop, BadId, BrokenInside, Spy]
  @defs Widgets.core() ++ @composites

  doctest LiveViewNative.UI.Composite

  setup do
    conn =
      build_conn()
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.put_req_header("accept", "text/html")

    {:ok, conn: conn}
  end

  # Helpers

  defp row(attrs), do: Widget.new("SettingRow", attrs)

  defp expand(tree, defs \\ @defs) do
    {:ok, filled} = WidgetDef.validate_tree(tree, defs)
    Composite.expand(filled, defs)
  end

  defp expand_with_origins(tree, defs \\ @defs) do
    {:ok, filled} = WidgetDef.validate_tree(tree, defs)
    Composite.expand_with_origins(filled, defs)
  end

  # The tree a `SettingRow` builds, written by hand.
  defp expected_row(id, title, opts) do
    switch_attrs =
      [
        id: "#{id}-switch",
        label: title,
        checked: Keyword.get(opts, :checked, false),
        disabled: Keyword.get(opts, :disabled, false)
      ] ++
        if(opts[:action], do: [action: opts[:action]], else: []) ++
        if opts[:on_change], do: [events: [on_change: opts[:on_change]]], else: []

    description =
      case opts[:description] do
        nil -> []
        text -> [Widget.new("Text", [id: "#{id}-description", style: :caption], [text])]
      end

    Widget.new("Column", [], [Widget.new("Switch", switch_attrs) | description])
  end

  defp filled(tree) do
    {:ok, filled} = WidgetDef.validate_tree(tree, Widgets.core())
    filled
  end

  defp types(%Widget{type: type, children: children}),
    do: [type | Enum.flat_map(children, &types/1)]

  defp types(_text), do: []

  defp ids(%Widget{id: id, children: children}),
    do: List.wrap(id) ++ Enum.flat_map(children, &ids/1)

  defp ids(_text), do: []

  defp composite_types, do: Enum.map(@composites, & &1.__widget_def__().type)

  defp refute_composites(tree) do
    for type <- types(tree), do: refute(type in composite_types(), type)
  end

  defp app_node(html) do
    {:ok, doc} = Floki.parse_document(html)
    assert [node] = Floki.find(doc, "div.lvn-app")
    node
  end

  defp app_html(html) do
    {"div", _attrs, children} = app_node(html)
    Floki.raw_html(children)
  end

  defp normalized(html), do: html |> Floki.parse_fragment!() |> Floki.raw_html()

  defp app(conn, variant \\ "default") do
    {:ok, view, _html} =
      live_isolated(conn, CompositeAppLive, session: %{"variant" => variant})

    send(view.pid, {:observe, self()})
    view
  end

  defp unwrap(%Plug.Conn.WrapperError{reason: reason}), do: unwrap(reason)
  defp unwrap(%{reason: {exception, _stack}}) when is_exception(exception), do: exception
  defp unwrap(exception), do: exception

  defp mount_error(fun) do
    try do
      fun.()
      flunk("expected the mount to raise")
    rescue
      e -> unwrap(e)
    catch
      :exit, reason -> unwrap(%{reason: reason})
    end
  end

  defp warnings(fun), do: ExUnit.CaptureLog.capture_log([level: :warning], fun)

  defp wire(id, extra \\ %{}) do
    Map.merge(%{"lvn_widget" => id, "lvn_event" => "on_change", "value" => "true"}, extra)
  end

  defp switch_attrs(view, id) do
    assert [{"input", attrs, _}] = view |> render() |> app_node() |> Floki.find("input##{id}")
    attrs
  end

  # Expansion

  describe "expand/2" do
    test "replaces one SettingRow with the core widgets it builds" do
      tree =
        row(id: "wifi", title: "Wi-Fi", description: "Join known networks", checked: true)

      assert {:ok, expanded} = expand(tree)
      refute_composites(expanded)

      assert expanded ==
               filled(
                 expected_row("wifi", "Wi-Fi", checked: true, description: "Join known networks")
               )
    end

    test "two SettingRows with different ids expand side by side" do
      tree =
        Widget.new("Column", [], [
          row(id: "wifi", title: "Wi-Fi"),
          row(id: "bt", title: "Bluetooth")
        ])

      assert {:ok, expanded} = expand(tree)
      refute_composites(expanded)
      assert ids(expanded) == ["wifi-switch", "bt-switch"]
    end

    test "a composite whose build/1 returns another composite is expanded again" do
      tree = Widget.new("WifiSetting", id: "net", checked: true, events: [on_change: "wifi"])

      assert {:ok, expanded} = expand(tree)
      refute_composites(expanded)

      assert expanded ==
               filled(expected_row("net-row", "Wi-Fi", checked: true, on_change: "wifi"))
    end

    test "a tree with no composite comes back unchanged" do
      tree = Widget.new("Column", [], [Widget.new("Text", [], ["Hi"])])
      {:ok, filled} = WidgetDef.validate_tree(tree, @defs)

      assert {:ok, same} = Composite.expand(filled, @defs)
      assert same === filled
      assert Composite.expand(tree, Widgets.core()) === {:ok, tree}
      assert Composite.expand_with_origins(filled, @defs) === {:ok, filled, %{}}
    end

    test "children passed through keep their ids, and composites among them expand" do
      tree =
        Widget.new("Section", [id: "net", title: "Network"], [
          Widget.new("Button", id: "save", label: "Save"),
          row(id: "wifi", title: "Wi-Fi")
        ])

      assert {:ok, expanded} = expand(tree)
      refute_composites(expanded)
      assert ids(expanded) == ["net-title", "save", "wifi-switch"]
    end

    test "build/1 gets only the validated %Widget{}, with no environment, theme or platform" do
      Process.delete(:composite_spy_arg)
      tree = Widget.new("Spy", id: "spy")

      assert {:ok, _expanded} = expand(tree)
      assert %Widget{} = arg = Process.get(:composite_spy_arg)
      assert arg == %Widget{type: "Spy", id: "spy", props: %{label: "Spy"}}

      assert arg |> Map.from_struct() |> Map.keys() |> Enum.sort() ==
               [:children, :events, :id, :props, :type]

      for key <- [:environment, :theme, :platform], do: refute(Map.has_key?(arg.props, key))
      assert {:build, 1} in SettingRow.__info__(:functions)
      refute {:build, 2} in SettingRow.__info__(:functions)
    end
  end

  describe "expansion errors" do
    defp in_column(widget), do: Widget.new("Column", [], [Widget.new("Text", [], ["x"]), widget])

    test ":invalid_build when build/1 returns :oops" do
      assert {:error, [error]} = expand(in_column(Widget.new("BadBuild", [])))
      assert %{path: [1], field: :type, reason: :invalid_build, prop: nil} = error
      assert error.message =~ "BadBuild"
      assert error.message =~ ":oops"
    end

    test ":composite_too_deep for a composite that builds itself" do
      assert {:error, [error]} = expand(in_column(Widget.new("Loop", id: "loop")))
      assert %{path: [1], field: :type, reason: :composite_too_deep} = error
      assert error.message =~ "32"
    end

    test ":missing_id for a SettingRow without an id" do
      assert {:error, [error]} = expand(in_column(row(title: "Wi-Fi")))
      assert %{path: [1], field: :id, reason: :missing_id, prop: nil} = error
      assert error.message =~ "SettingRow"
    end

    test ":id_outside_composite for an inner id that does not start with the composite id" do
      assert {:error, [error]} = expand(in_column(Widget.new("BadId", id: "wifi")))
      assert %{path: [1], field: :id, reason: :id_outside_composite, build_path: [0]} = error
      assert error.message =~ ~s("switch")
      assert error.message =~ ~s("wifi-")
    end

    test "an error of a composite among passed children has that composite's path" do
      tree = Widget.new("Section", [id: "net", title: "Network"], [row(title: "Wi-Fi")])

      assert {:error, [%{path: [0], reason: :missing_id}]} = expand(tree)
    end

    test "a validation error inside the built tree moves to the composite" do
      assert {:error, [error]} = expand(in_column(Widget.new("BrokenInside", [])))
      assert %{path: [1], build_path: [0], reason: :unknown_prop, prop: :colour} = error
      assert error.message =~ "BrokenInside"
    end

    test "a built widget missing from defs is :unknown_widget_type at the composite" do
      defs = [Widgets.Column, Widgets.Switch, SettingRow]
      tree = Widget.new("Column", [], [row(id: "wifi", title: "Wi-Fi", description: "On")])

      assert {:error, [error]} = expand(tree, defs)
      assert %{path: [0], build_path: [1], reason: :unknown_widget_type} = error
      assert error.message =~ "SettingRow"
    end

    test ":duplicate_id found after expansion keeps its reason and gets a build_path" do
      tree =
        Widget.new("Column", [], [
          Widget.new("Text", [id: "wifi-switch"], ["x"]),
          row(id: "wifi", title: "Wi-Fi")
        ])

      assert {:error, [error]} = expand(tree)
      assert %{path: [1], build_path: [0], field: :id, reason: :duplicate_id} = error
      assert error.message =~ "SettingRow"
    end
  end

  describe "render errors through locate_errors/2 (D3)" do
    test "a blank title gives :blank_label at the composite, naming SettingRow (4.1.2, 2.5.3)" do
      tree = in_column(row(id: "wifi", title: "  "))

      assert {:ok, expanded, origins} = expand_with_origins(tree)
      assert {:error, errors} = HTMLRenderer.render(expanded, [])
      assert [error] = errors |> Composite.locate_errors(origins) |> only(:blank_label)

      assert error.path == [1]
      assert error.build_path == [0]
      assert error.message =~ "SettingRow"
    end

    test "the same action on two rows gives :duplicate_action at the second row (2.1.4)" do
      tree =
        Widget.new("Column", [], [
          row(id: "wifi", title: "Wi-Fi", action: "toggle_wifi"),
          row(id: "bt", title: "Bluetooth", action: "toggle_wifi")
        ])

      assert {:ok, expanded, origins} = expand_with_origins(tree)

      assert {:error, errors} =
               HTMLRenderer.render(expanded, keymap: CompositeAppLive.default_keymap())

      assert [error] = errors |> Composite.locate_errors(origins) |> only(:duplicate_action)
      assert error.path == [1]
      assert error.build_path == [0]
      assert error.message =~ "SettingRow"
    end

    test "HTMLRenderer still rejects an unexpanded SettingRow" do
      assert {:error, errors} = HTMLRenderer.render(row(id: "wifi", title: "Wi-Fi"), [])
      assert Enum.any?(errors, &(&1.reason == :unknown_widget_type))
    end

    test "locate_errors/2 leaves errors outside composites unchanged" do
      errors = [%{path: [0], reason: :x, message: "m"}, %{path: nil, reason: :y, message: "n"}]

      assert Composite.locate_errors(errors, %{[1] => %{path: [1], type: "A", build_path: []}}) ==
               errors
    end
  end

  defp only(errors, reason), do: Enum.filter(errors, &(&1.reason == reason))

  # App integration

  describe "use LiveViewNative.UI.App with composites" do
    defp compile_app(name, widgets) do
      module = Module.concat(__MODULE__, name)

      Code.compile_string("""
      defmodule #{inspect(module)} do
        use Phoenix.LiveView
        use LiveViewNative.UI.App, widgets: #{widgets}
        def widget_tree(_assigns), do: LiveViewNative.UI.Widget.new("Text", [], ["x"])
      end
      """)

      module
    end

    test "core widgets plus SettingRow compile" do
      core = Widgets.core() |> Enum.map_join(", ", &inspect/1)
      module = compile_app("CoreAndRow", "[#{core}, #{inspect(SettingRow)}]")
      assert SettingRow in module.__lvn_ui_app__().widgets
    end

    test "a non-composite module of a non-core type still raises the existing error" do
      Code.compile_string("""
      defmodule LiveViewNative.UI.CompositeTest.Fancy do
        use LiveViewNative.UI.WidgetDef, type: "Fancy"
        accessibility role: :generic
      end
      """)

      error =
        assert_raise ArgumentError, fn ->
          compile_app("FancyApp", "[LiveViewNative.UI.CompositeTest.Fancy]")
        end

      assert error.message =~
               "LiveViewNative.UI.CompositeTest.Fancy in :widgets declares type \"Fancy\", " <>
                 "but LiveViewNative.UI.HTMLRenderer renders only the types"
    end

    test "a composite that takes a core type raises, naming both modules" do
      error =
        assert_raise ArgumentError, fn ->
          compile_app("CoreNameApp", "[LiveViewNative.UI.TestComposites.CoreName]")
        end

      assert error.message =~ "LiveViewNative.UI.TestComposites.CoreName"
      assert error.message =~ "LiveViewNative.UI.Widgets.Button"
      assert error.message =~ ~s(type "Button")
    end
  end

  describe "a running App" do
    test "renders exactly the HTML of the hand-written expanded tree", %{conn: conn} do
      {:ok, _view, html} = live_isolated(conn, CompositeAppLive)

      expected =
        Widget.new("Column", [], [
          expected_row("wifi", "Wi-Fi",
            description: "Join known networks",
            action: "toggle_wifi",
            on_change: "wifi"
          ),
          expected_row("bt", "Bluetooth", checked: true, on_change: "bt")
        ])

      {:ok, state} = HTMLRenderer.render(expected, keymap: CompositeAppLive.default_keymap())

      assert app_html(html) == normalized(HTMLRenderer.html(state))
      refute html =~ "SettingRow"
    end

    test "the template converts a SettingRow with typed attributes (D7)" do
      assigns = %{wifi: true}

      rendered = ~LVN"""
      <SettingRow id="wifi" title="Wi-Fi" checked={@wifi} on_change="wifi" />
      """

      assert {:ok, %Widget{type: "SettingRow", id: "wifi", props: props, events: events}} =
               Template.to_widget(rendered, widgets: [SettingRow])

      assert props.checked == true
      assert events == %{on_change: "wifi"}
    end

    test "toggling wifi-switch calls handle_event with the inner Switch event", %{conn: conn} do
      view = app(conn)

      toggle(view, "wifi-switch")

      assert_receive {:lvn_event, "wifi",
                      %Event{
                        widget_id: "wifi-switch",
                        widget_type: "Switch",
                        event: :on_change,
                        value: true
                      }}

      assert_widget(view, id: "wifi-switch", state: [checked: true])
      assert {"checked", "checked"} in switch_attrs(view, "wifi-switch")
    end

    test "a message for wifi-switch with another handler name is rejected", %{conn: conn} do
      view = app(conn)

      log = warnings(fn -> render_hook(view, "bt", wire("wifi-switch")) end)

      assert log =~ ":unbound_event"
      refute_received {:lvn_event, _, _}
      assert_widget(view, id: "wifi-switch", state: [checked: false])
    end

    test "two rows with different ids render; the same id is :duplicate_id", %{conn: conn} do
      {:ok, _view, html} = live_isolated(conn, CompositeAppLive)
      ids = html |> app_node() |> Floki.find("input") |> Enum.flat_map(&Floki.attribute(&1, "id"))
      assert ids == ["wifi-switch", "bt-switch"]

      error =
        mount_error(fn ->
          live_isolated(conn, CompositeAppLive, session: %{"variant" => "same_id"})
        end)

      assert %RenderError{} = error
      assert Enum.any?(error.errors, &(&1.reason == :duplicate_id and &1.path == [1]))
    end

    test "a blank title raises a RenderError with :blank_label at the composite", %{conn: conn} do
      error =
        mount_error(fn ->
          live_isolated(conn, CompositeAppLive, session: %{"variant" => "blank"})
        end)

      assert %RenderError{} = error
      assert [blank] = only(error.errors, :blank_label)
      assert blank.path == [0]
      assert blank.build_path == [0]
      assert blank.message =~ "SettingRow"
    end

    test "the same action on two rows raises :duplicate_action at the second row",
         %{conn: conn} do
      error =
        mount_error(fn ->
          live_isolated(conn, CompositeAppLive, session: %{"variant" => "same_action"})
        end)

      assert [dup] = only(error.errors, :duplicate_action)
      assert dup.path == [1]
      assert dup.build_path == [0]
    end
  end

  describe "streams and screens" do
    test "a SettingRow stream item renders the expanded HTML", %{conn: conn} do
      {:ok, _view, html} = live_isolated(conn, CompositeStreamLive)
      refute html =~ "SettingRow"

      {:ok, doc} = Floki.parse_document(html)
      assert [{"li", _attrs, children}] = Floki.find(doc, "ul#settings li")

      item =
        expected_row("settings-1", "Wi-Fi", checked: true, description: "Join known networks")

      {:ok, item} = WidgetDef.validate_tree(%{item | id: "settings-1"}, Widgets.core())
      list = Widget.new("ListView", id: "settings", label: "Settings", stream: "settings")
      {:ok, expected} = HTMLRenderer.render_list_item(list, item, [])

      assert Floki.raw_html(children) == normalized(expected)
      assert Floki.find(doc, "input#settings-1-switch") != []
    end

    test "a SettingRow in a ScreenHost screen renders and its events reach the screen",
         %{conn: conn} do
      {:ok, view, html} = live_isolated(conn, CompositeHostLive)
      refute html =~ "SettingRow"
      assert screen_html(html) =~ network_html()

      toggle(view, "wifi-switch")

      assert_receive {:screen_event, :network,
                      %Event{widget_id: "wifi-switch", widget_type: "Switch", value: true}}

      assert_widget(view, id: "wifi-switch", role: :switch, state: [checked: true])
    end

    test "a ~LVN SettingRow in a nested ScreenManager screen renders and routes to that screen",
         %{conn: conn} do
      {:ok, view, html} = live_isolated(conn, CompositeNestedHostLive)
      refute html =~ "SettingRow"
      assert screen_html(html) =~ network_html()

      toggle(view, "wifi-switch")

      assert_receive {:screen_event, :radio, %Event{widget_id: "wifi-switch", value: true}}
      refute_received {:screen_event, :outer, _}
      assert_widget(view, id: "wifi-switch", state: [checked: true])
    end
  end

  defp screen_html(html) do
    {:ok, doc} = Floki.parse_document(html)
    doc |> Floki.find("#lvn-screen") |> Floki.raw_html()
  end

  defp network_html do
    tree = expected_row("wifi", "Wi-Fi", description: "Join known networks", on_change: "wifi")
    {:ok, state} = HTMLRenderer.render(Widget.new("Column", [], [tree]), [])
    state |> HTMLRenderer.html() |> normalized() |> String.replace(~r/^<div[^>]*>|<\/div>$/, "")
  end

  describe "TestRenderer" do
    test "reads the expanded tree, while ops patch the source tree" do
      source = Widget.new("Column", [], [row(id: "wifi", title: "Wi-Fi")])

      assert {:ok, state} = TestRenderer.render(source, defs: @defs)

      assert %{role: :switch, name: "Wi-Fi"} =
               TestRenderer.find(state, "wifi-switch") |> info(state)

      refute_composites(TestRenderer.tree(state))

      new = Widget.new("Column", [], [row(id: "wifi", title: "Wireless")])
      ops = LiveViewNative.UI.Diff.diff(source, new)

      assert {:ok, state} = TestRenderer.apply_ops(state, ops)
      assert %{name: "Wireless"} = TestRenderer.find(state, "wifi-switch") |> info(state)
    end

    test "returns expansion errors like validation errors" do
      assert {:error, [%{reason: :missing_id}]} =
               TestRenderer.render(row(title: "Wi-Fi"), defs: @defs)
    end
  end

  defp info({:ok, %Widget{id: id}}, state) do
    Enum.find(TestRenderer.accessibility(state), &(&1.id == id))
  end

  # Accessibility of the example, through the core widgets it builds

  describe "accessibility of SettingRow" do
    test "role, name and state (1.3.1, 4.1.2)", %{conn: conn} do
      view = app(conn)

      assert_widget(view,
        id: "wifi-switch",
        role: :switch,
        name: "Wi-Fi",
        state: [checked: false, disabled: false]
      )

      toggle(view, "wifi-switch")

      assert_widget(view,
        id: "wifi-switch",
        role: :switch,
        name: "Wi-Fi",
        state: [checked: true, disabled: false]
      )
    end

    test "a disabled row exposes disabled and a toggle is rejected as :disabled", %{conn: conn} do
      view = app(conn, "disabled")
      assert_widget(view, id: "wifi-switch", state: [checked: false, disabled: true])

      {:ok, tree} =
        expand(
          Widget.new("Column", [], [
            row(id: "wifi", title: "Wi-Fi", disabled: true, events: [on_change: "wifi"])
          ])
        )

      assert Event.decode(tree, @defs, wire("wifi-switch")) == {:error, :disabled}

      log = warnings(fn -> render_hook(view, "wifi", wire("wifi-switch")) end)
      assert log =~ ":disabled"
      refute_received {:lvn_event, _, _}
    end

    test "the description is text right after the switch; none when blank (1.3.1)" do
      {:ok, state} =
        TestRenderer.render(
          row(id: "wifi", title: "Wi-Fi", description: "Join known networks"),
          defs: @defs
        )

      exposed =
        state
        |> TestRenderer.accessibility()
        |> Enum.reject(& &1.hidden)
        |> Enum.map(&{&1.id, &1.role})

      assert exposed == [{nil, :generic}, {"wifi-switch", :switch}, {"wifi-description", :text}]
      assert TestRenderer.text(state) =~ "Join known networks"

      for description <- [nil, "", "   "] do
        assert {:ok, %Widget{children: [%Widget{type: "Switch"}]}} =
                 expand(row(id: "wifi", title: "Wi-Fi", description: description))
      end
    end

    test "assert_accessible/1 passes for the live view with two rows (1.1.1, 1.3.1, 4.1.2)",
         %{conn: conn} do
      view = app(conn)
      assert_accessible(view)
      assert accessibility_problems(view) == []
    end

    test "keyboard: native checkboxes in tree order, no tabindex, no hook (2.1.1, 2.1.2, 2.4.3)",
         %{conn: conn} do
      view = app(conn)
      node = view |> render() |> app_node()

      inputs = Floki.find(node, "input")
      assert Enum.flat_map(inputs, &Floki.attribute(&1, "id")) == ["wifi-switch", "bt-switch"]

      for input <- inputs do
        assert Floki.attribute(input, "type") == ["checkbox"]
        assert Floki.attribute(input, "role") == ["switch"]
      end

      # The wrapper's own LvnHotkeys hook is the App's, not the composite's.
      {"div", _attrs, content} = node
      assert Floki.find(content, "[tabindex]") == []
      assert Floki.find(content, "[phx-hook]") == []
    end

    test "hotkey: the switch shows the keymap hotkey and firing it runs the handler (2.1.4)",
         %{conn: conn} do
      view = app(conn)
      attrs = switch_attrs(view, "wifi-switch")
      assert {"aria-keyshortcuts", "Control+Shift+W"} in attrs

      hint = view |> render() |> app_node() |> Floki.find("label kbd.lvn-hotkey")
      assert Floki.text(hint) =~ "W"

      render_hook(view, "wifi", wire("wifi-switch", %{"lvn_hotkey" => "Control+Shift+W"}))

      assert_receive {:lvn_event, "wifi",
                      %Event{widget_id: "wifi-switch", event: :on_change, value: true}}
    end

    test "hotkey: remapping changes the hint and turning it off removes it (2.1.4)",
         %{conn: conn} do
      view = app(conn)

      send(view.pid, {:remap, :toggle_wifi, "Ctrl+Shift+E"})
      assert {"aria-keyshortcuts", "Control+Shift+E"} in switch_attrs(view, "wifi-switch")

      log =
        warnings(fn ->
          render_hook(view, "wifi", wire("wifi-switch", %{"lvn_hotkey" => "Control+Shift+W"}))
        end)

      assert log =~ ":stale_hotkey"
      refute_received {:lvn_event, _, _}

      send(view.pid, {:disable_hotkey, :toggle_wifi})
      refute List.keymember?(switch_attrs(view, "wifi-switch"), "aria-keyshortcuts", 0)
      assert view |> render() |> app_node() |> Floki.find("kbd.lvn-hotkey") == []
    end

    test "hotkey: a single-character hotkey follows the keymap rules unchanged (2.1.4)" do
      alias LiveViewNative.UI.Action
      alias LiveViewNative.UI.Action.Keymap

      {:ok, keymap} =
        Keymap.new([Action.new!(id: :toggle_wifi, label: "Toggle Wi-Fi", hotkeys: %{web: "W"})])

      {:ok, tree} =
        expand(
          row(id: "wifi", title: "Wi-Fi", action: "toggle_wifi", events: [on_change: "wifi"])
        )

      shortcut = fn keymap ->
        {:ok, state} = HTMLRenderer.render(tree, keymap: keymap)
        {:ok, doc} = Floki.parse_fragment(HTMLRenderer.html(state))
        doc |> Floki.find("input#wifi-switch") |> Floki.attribute("aria-keyshortcuts")
      end

      assert [_shortcut] = shortcut.(keymap)
      assert shortcut.(Keymap.disable_single_character(keymap)) == []
    end

    test "visual: only core types and lvn-* classes, no style attribute (1.4.1, 1.4.3, 1.4.10)",
         %{conn: conn} do
      {:ok, tree} =
        expand(
          Widget.new("Column", [], [
            row(id: "wifi", title: "Wi-Fi", description: "Join"),
            row(id: "bt", title: "Bluetooth")
          ])
        )

      core = Enum.map(Widgets.core(), & &1.__widget_def__().type)
      for type <- types(tree), do: assert(type in core, type)

      node = conn |> app() |> render() |> app_node()

      classes =
        node
        |> Floki.find("[class]")
        |> Enum.flat_map(&Floki.attribute(&1, "class"))
        |> Enum.flat_map(&String.split/1)

      assert classes != []
      for class <- classes, do: assert(String.starts_with?(class, "lvn-"), class)
      assert Floki.find(node, "[style]") == []
    end
  end

  # The documented example

  describe "the documented SettingRow" do
    defp example_body(text) do
      lines = String.split(text, "\n")
      start = Enum.find_index(lines, &(&1 =~ ~r/defmodule \S*SettingRow do/))
      assert start, "no SettingRow module in the text"
      [indent] = Regex.run(~r/^\s*/, Enum.at(lines, start))

      lines
      |> Enum.drop(start + 1)
      |> Enum.take_while(&(&1 != indent <> "end"))
      |> Enum.map(&String.trim/1)
    end

    defp tested_source, do: example_body(File.read!("test/support/ui_composites.ex"))

    test "the WidgetDef moduledoc shows the tested source" do
      {:docs_v1, _, _, _, %{"en" => moduledoc}, _, _} = Code.fetch_docs(WidgetDef)
      assert moduledoc =~ "## Composite widgets"
      assert example_body(moduledoc) == tested_source()
    end

    test "docs/implementation-flow/R-036.md shows the tested source" do
      assert example_body(File.read!("docs/implementation-flow/R-036.md")) == tested_source()
    end

    test "the example holds no HTML, CSS, JavaScript or platform code" do
      source = Enum.join(tested_source(), "\n")

      for banned <- ["<div", "<span", "class=", "style=", "phx-", "JS.", "web", "ios", "android"] do
        refute String.contains?(String.downcase(source), String.downcase(banned)), banned
      end
    end

    test "the ADR and the how-to exist, and README and accessibility.md link the how-to" do
      assert File.exists?("docs/adr/R-036.md")
      assert File.exists?("docs/implementation-flow/R-036.md")

      # Outside the roadmap markers, which only the pipeline edits.
      [before, rest] = String.split(File.read!("README.md"), "<!-- factory:roadmap:start -->")
      [_roadmap, after_roadmap] = String.split(rest, "<!-- factory:roadmap:end -->")
      assert before <> after_roadmap =~ "docs/implementation-flow/R-036.md"

      accessibility = File.read!("docs/accessibility.md")
      assert accessibility =~ "Composite widgets"
      assert accessibility =~ "docs/implementation-flow/R-036.md"
    end
  end
end
