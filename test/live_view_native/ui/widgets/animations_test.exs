defmodule LiveViewNative.UI.Widgets.AnimationsTest do
  # AnimatedContainer, AnimatedOpacity and AnimatedSwitcher
  # (docs/adr/R-033.md): definitions, defaults, validation and structure
  # errors, the ~LVN sigil, HTML output, TestRenderer accessibility,
  # assert_accessible/1, hotkeys, events into hidden content in a running
  # App, and the single code base.
  use ExUnit.Case, async: true
  use LiveViewNative.UI.Test

  import ExUnit.CaptureLog
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import LiveViewNative.Component, only: [sigil_LVN: 2]

  alias LiveViewNative.UI.{
    Action,
    Animation,
    HTMLRenderer,
    Template,
    TestRenderer,
    Widget,
    WidgetDef,
    Widgets
  }

  alias LiveViewNative.UI.Action.Keymap
  alias LiveViewNative.UI.Widgets.{AnimatedContainer, AnimatedOpacity, AnimatedSwitcher}
  alias LiveViewNativeTest.UI.AnimationsAppLive

  @endpoint LiveViewNativeTest.Endpoint

  doctest LiveViewNative.UI.Animation

  @modules [AnimatedContainer, AnimatedOpacity, AnimatedSwitcher]
  @types ~w(AnimatedContainer AnimatedOpacity AnimatedSwitcher)

  # Builders

  defp save(props \\ []),
    do: Widget.new("Button", Keyword.merge([id: "save", label: "Save"], props))

  defp container(props \\ [], children \\ [save()]),
    do: Widget.new("AnimatedContainer", props, children)

  defp opacity(props \\ [], children \\ [save()]),
    do: Widget.new("AnimatedOpacity", props, children)

  defp switcher(props \\ [], children \\ [save()]),
    do: Widget.new("AnimatedSwitcher", Keyword.merge([id: "panel"], props), children)

  # One instance of each widget around `child`, with the default props.
  defp each_widget(child) do
    [container([], [child]), opacity([], [child]), switcher([], [child])]
  end

  defp keymap do
    {:ok, keymap} = Keymap.new([Action.new!(id: :save, label: "Save", hotkeys: %{web: "Alt+S"})])
    keymap
  end

  defp validate(tree), do: WidgetDef.validate_tree(tree, Widgets.core())

  defp errors(tree) do
    assert {:error, errors} = validate(tree)
    errors
  end

  defp html!(tree, opts \\ []) do
    case HTMLRenderer.render(tree, opts) do
      {:ok, state} -> HTMLRenderer.html(state)
      {:error, errors} -> flunk("render failed: #{inspect(errors)}")
    end
  end

  defp test_state(tree) do
    assert {:ok, state} = TestRenderer.render(tree, defs: Widgets.core())
    state
  end

  defp nodes(tree), do: TestRenderer.accessibility(test_state(tree))

  defp root(html), do: html |> Floki.parse_fragment!() |> hd()

  defp moduledoc(module) do
    {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(module)
    doc
  end

  describe "definitions" do
    test "Widgets.core/0 ends with AnimatedContainer, AnimatedOpacity, AnimatedSwitcher and R-034's GestureDetector" do
      assert Enum.take(Widgets.core(), -5) ==
               [Widgets.CircularProgress | @modules] ++ [Widgets.GestureDetector]

      assert Enum.map(@modules, & &1.__widget_def__().type) == @types
    end

    test "AnimatedContainer has every Container prop with the same type, plus duration and curve" do
      container_props =
        Enum.map(Widgets.Container.__widget_def__().props, &{&1.name, &1.type, &1.default})

      props = Enum.map(AnimatedContainer.__widget_def__().props, &{&1.name, &1.type, &1.default})

      assert props ==
               container_props ++
                 [
                   {:duration, :integer, 300},
                   {:curve, {:one_of, [:linear, :ease, :ease_in, :ease_out, :ease_in_out]},
                    :linear}
                 ]
    end

    test "AnimatedOpacity and AnimatedSwitcher props, defaults and types" do
      curve = {:one_of, Animation.curves()}

      assert Enum.map(AnimatedOpacity.__widget_def__().props, &{&1.name, &1.type, &1.default}) ==
               [
                 {:opacity, :number, 1},
                 {:decorative, :boolean, false},
                 {:duration, :integer, 300},
                 {:curve, curve, :linear}
               ]

      assert Enum.map(AnimatedSwitcher.__widget_def__().props, &{&1.name, &1.type, &1.default}) ==
               [{:duration, :integer, 300}, {:curve, curve, :linear}]
    end

    test "the animation props use the Animation constants" do
      assert Animation.curves() == [:linear, :ease, :ease_in, :ease_out, :ease_in_out]
      assert Animation.default_duration() == 300
      assert Animation.default_curve() == :linear
      # The same cap as screen transitions.
      assert Animation.max_duration() == 5000
    end

    test "every prop has a default or is optional" do
      for module <- @modules, prop <- module.__widget_def__().props do
        refute prop.required, "#{inspect(module)} #{prop.name}"
      end
    end

    test "role :generic and no events, so no action and no hotkey (2.1.4)" do
      for module <- @modules do
        definition = module.__widget_def__()
        assert definition.accessibility.role == :generic, inspect(module)
        assert definition.accessibility.decorative == false
        assert definition.events == %{}, inspect(module)
        refute Enum.any?(definition.props, &(&1.name == :action)), inspect(module)
      end

      assert AnimatedOpacity.__widget_def__().accessibility.hidden ==
               [{:prop, :decorative}, {:equals, :opacity, 0}]

      refute Map.has_key?(AnimatedContainer.__widget_def__().accessibility, :hidden)
      refute Map.has_key?(AnimatedSwitcher.__widget_def__().accessibility, :hidden)
    end

    test "each moduledoc has Props, HTML and Accessibility and points at the ADR" do
      for module <- @modules ++ [Animation] do
        assert moduledoc(module) =~ "docs/adr/R-033.md", inspect(module)
      end

      for module <- @modules do
        doc = moduledoc(module)
        assert doc =~ "## Accessibility", inspect(module)
        assert doc =~ "HTMLRenderer", inspect(module)
        assert doc =~ "Props", inspect(module)
      end

      assert moduledoc(AnimatedSwitcher) =~ "Snackbar"
      assert moduledoc(AnimatedSwitcher) =~ "not** announced"

      doc = moduledoc(Widgets)
      for module <- @modules, do: assert(doc =~ inspect(module))
      assert doc =~ "docs/adr/R-033.md"
      assert doc =~ "all widget items through R-034 are in place"
    end
  end

  describe "validate_tree/2" do
    test "fills duration: 300 and curve: :linear on each widget when absent" do
      for tree <- each_widget(save()) do
        assert {:ok, %Widget{props: props}} = validate(tree)
        assert props.duration == 300, tree.type
        assert props.curve == :linear, tree.type
      end

      assert {:ok, %Widget{props: %{opacity: 1, decorative: false}}} = validate(opacity())
    end

    test "every widget validates with no animation props given" do
      assert {:ok, _} = validate(Widget.new("AnimatedContainer"))
      assert {:ok, _} = validate(container())
      assert {:ok, _} = validate(opacity())
      assert {:ok, _} = validate(Widget.new("AnimatedSwitcher", [], [save()]))
    end

    test "accepts every curve and the duration bounds" do
      for curve <- Animation.curves(), duration <- [0, 300, 5000], tree <- each_widget(save()) do
        tree = %{tree | props: Map.merge(tree.props, %{curve: curve, duration: duration})}
        assert {:ok, _} = validate(tree), "#{tree.type} #{curve} #{duration}"
      end
    end

    test "curve: :bounce is :invalid_prop_value" do
      for tree <- each_widget(save()) do
        tree = %{tree | props: Map.put(tree.props, :curve, :bounce)}

        assert [%{reason: :invalid_prop_value, prop: :curve, path: []}] = errors(tree),
               tree.type
      end
    end

    test "duration -1 and 5001 are :out_of_range, 1.5 is :invalid_prop_value, all naming :duration" do
      for tree <- each_widget(save()),
          {duration, reason} <- [
            {-1, :out_of_range},
            {5001, :out_of_range},
            {1.5, :invalid_prop_value}
          ] do
        tree = %{tree | props: Map.put(tree.props, :duration, duration)}

        assert [%{reason: ^reason, prop: :duration, field: :props, path: []} = error] =
                 errors(tree),
               "#{tree.type} #{duration}"

        assert error.message =~ "duration"
      end
    end

    test "opacity outside 0..1 is :out_of_range, naming :opacity" do
      for value <- [1.5, -0.1, 2, -1] do
        assert [%{reason: :out_of_range, prop: :opacity, path: []}] =
                 errors(opacity(opacity: value)),
               inspect(value)
      end

      # Even with decorative: true.
      assert [%{reason: :out_of_range, prop: :opacity}] =
               errors(opacity(opacity: 1.5, decorative: true))
    end

    test "opacity: 0.5 needs decorative: true (:partial_opacity, 1.4.3)" do
      assert [%{reason: :partial_opacity, prop: :opacity, path: []} = error] =
               errors(opacity(opacity: 0.5))

      assert error.message =~ "decorative: true"

      assert [%{reason: :partial_opacity}] = errors(opacity(opacity: 0.5, decorative: false))

      for props <- [
            [opacity: 0.5, decorative: true],
            [opacity: 0.01, decorative: true],
            [opacity: 0],
            [opacity: 0.0],
            [opacity: 1],
            [opacity: 1.0],
            [opacity: 0, decorative: true]
          ] do
        assert {:ok, _} = validate(opacity(props)), inspect(props)
      end
    end

    test "an AnimatedSwitcher child without an id is :missing_child_id" do
      for child <- [Widget.new("Text", [], ["Hi"]), Widget.new("Text", [id: " "], ["Hi"])] do
        assert [%{reason: :missing_child_id, field: :children, path: []} = error] =
                 errors(switcher([], [child]))

        assert error.message =~ "id"
      end
    end

    test "an AnimatedSwitcher text child is :invalid_child" do
      assert [%{reason: :invalid_child, field: :children}] = errors(switcher([], ["Hi"]))
    end

    test "AnimatedSwitcher and AnimatedOpacity with zero or two children are :invalid_child" do
      two = [save(), save(id: "other", label: "Other")]

      for build <- [&switcher/2, &opacity/2], children <- [[], two] do
        tree = build.([], children)

        assert [%{reason: :invalid_child, field: :children, path: []} = error] = errors(tree),
               "#{tree.type} #{length(children)}"

        assert error.message =~ "exactly one child"
      end
    end

    test "AnimatedContainer with two children is :invalid_child; zero or one is fine" do
      assert [%{reason: :invalid_child, field: :children, path: []}] =
               errors(container([], [save(), save(id: "other", label: "Other")]))

      assert {:ok, _} = validate(container([], []))
      assert {:ok, _} = validate(container([], [save()]))
    end

    test "errors deep in a tree carry their path" do
      tree = Widget.new("Column", [], [Widget.new("Text", [], ["x"]), opacity(opacity: 0.5)])
      assert [%{reason: :partial_opacity, path: [1]}] = errors(tree)
    end

    test "a ~LVN screen with all three tags parses and validates against Widgets.core/0" do
      assigns = %{}

      rendered = ~LVN"""
      <Column>
        <AnimatedContainer padding="16" color="surface" duration="250" curve="ease_out"><Text>Box</Text></AnimatedContainer>
        <AnimatedOpacity opacity="0" duration="400" curve="ease_in"><Button id="save" label="Save" /></AnimatedOpacity>
        <AnimatedSwitcher id="panel" curve="ease_in_out"><Text id="saved">Saved</Text></AnimatedSwitcher>
      </Column>
      """

      assert {:ok, %Widget{type: "Column", children: [box, fade, panel]} = tree} =
               Template.to_widget(rendered, widgets: Widgets.core())

      # The template converts each attribute by its prop type and fills
      # the defaults of absent props.
      assert box.props == %{padding: 16, color: :surface, duration: 250, curve: :ease_out}
      assert fade.props == %{opacity: 0, duration: 400, curve: :ease_in, decorative: false}
      assert panel.id == "panel"
      assert panel.props == %{curve: :ease_in_out, duration: 300}
      assert {:ok, _} = validate(tree)
      assert {:ok, _} = HTMLRenderer.render(tree, [])
    end
  end

  describe "HTML" do
    test "AnimatedContainer: Container classes and sizes plus the animation class and duration" do
      html =
        html!(
          container([padding: 16, color: :surface, duration: 250, curve: :ease_out], [
            Widget.new("Text", [], ["Hi"])
          ])
        )

      assert html =~
               ~s(class="lvn-container lvn-container--surface lvn-animated lvn-animated--ease-out")

      assert html =~ "--lvn-padding:1rem"
      assert html =~ "--lvn-animation-duration:250ms"
      assert html =~ ~s(style="--lvn-padding:1rem;--lvn-animation-duration:250ms")
    end

    test "AnimatedContainer sizes are byte for byte those of Container" do
      props = [padding_x: 8, margin_y: 4, width: 320, height: 48, border: 1, radius: 8]

      container_html = html!(Widget.new("Container", props, []))
      animated_html = html!(container(props, []))

      [container_style] = container_html |> root() |> Floki.attribute("style")
      [animated_style] = animated_html |> root() |> Floki.attribute("style")

      assert animated_style == container_style <> ";--lvn-animation-duration:300ms"
      assert animated_html =~ ~s(class="lvn-container lvn-animated lvn-animated--linear")
    end

    test "each curve maps to its class" do
      for {curve, class} <- [
            linear: "linear",
            ease: "ease",
            ease_in: "ease-in",
            ease_out: "ease-out",
            ease_in_out: "ease-in-out"
          ] do
        assert html!(container([curve: curve], [])) =~ "lvn-animated--#{class}\""
        assert html!(opacity(curve: curve)) =~ "lvn-animated--#{class}\""
        assert html!(switcher(curve: curve)) =~ "lvn-animated--#{class}\""
      end
    end

    test "AnimatedContainer: a negative size is a render error, as for Container" do
      assert {:error, [%{reason: :out_of_range, prop: :padding}]} =
               HTMLRenderer.render(container([padding: -1], []), [])
    end

    test "AnimatedOpacity at 1 has no aria-hidden and no inert; at 0 it has both" do
      visible = html!(opacity(opacity: 1))

      assert visible =~
               ~s(<div class="lvn-animated-opacity lvn-animated lvn-animated--linear" style="--lvn-opacity:1;--lvn-animation-duration:300ms">)

      refute visible =~ "aria-hidden"
      refute visible =~ "inert"

      hidden = html!(opacity(opacity: 0))

      assert hidden =~
               ~s(<div class="lvn-animated-opacity lvn-animated lvn-animated--linear" aria-hidden="true" inert style="--lvn-opacity:0;--lvn-animation-duration:300ms">)
    end

    test "AnimatedOpacity with decorative: true is hidden at any opacity" do
      for value <- [1, 0.5, 0] do
        html = html!(opacity(opacity: value, decorative: true))
        assert html =~ ~s(aria-hidden="true" inert), inspect(value)
        assert html =~ "--lvn-opacity:#{value}"
      end

      assert html!(opacity(opacity: 0.0)) =~ ~s(aria-hidden="true" inert)
      assert html!(opacity(opacity: 0.0)) =~ "--lvn-opacity:0;"
    end

    test "AnimatedSwitcher wraps its child, keyed by the child's id, with the focus hook" do
      html = html!(switcher(duration: 200))

      assert html =~
               ~s(<div id="panel" class="lvn-animated-switcher" phx-hook="LvnSwitcher" tabindex="-1" data-lvn-child="save" style="--lvn-animation-duration:200ms"><div id="panel--save" class="lvn-animated-switcher__child lvn-animated lvn-animated--linear"><button id="save")

      doc = Floki.parse_fragment!(html)
      assert [wrapper] = Floki.find(doc, "#panel > div.lvn-animated-switcher__child")
      assert [_button] = Floki.find(wrapper, "button#save")
    end

    test "after the child id changes from a to b, the HTML holds b and no a" do
      child = &Widget.new("Button", id: &1, label: "Panel #{&1}")
      before = html!(switcher([], [child.("a")]))
      later = html!(switcher([], [child.("b")]))

      assert before =~ ~s(id="a")
      assert before =~ ~s(id="panel--a")

      assert later =~ ~s(id="b")
      assert later =~ ~s(id="panel--b")
      assert later =~ ~s(data-lvn-child="b")
      refute later =~ ~s(id="a")
      refute later =~ "panel--a"
    end

    test "the same child id keeps the wrapper id, so the child is patched in place" do
      before = html!(switcher([], [save(label: "Save")]))
      later = html!(switcher([], [save(label: "Store")]))

      [wrapper_before] =
        before |> Floki.parse_fragment!() |> Floki.find(".lvn-animated-switcher__child")

      [wrapper_later] =
        later |> Floki.parse_fragment!() |> Floki.find(".lvn-animated-switcher__child")

      assert Floki.attribute(wrapper_before, "id") == Floki.attribute(wrapper_later, "id")
    end

    test "the rendered ids are unique (4.1.1)" do
      widgets =
        save() |> each_widget() |> Enum.with_index() |> Enum.map(fn {w, i} -> rename(w, i) end)

      html = html!(Widget.new("Column", [], widgets))

      ids = html |> Floki.parse_fragment!() |> Floki.attribute("[id]", "id")
      assert ids == Enum.uniq(ids)
    end

    test "an AnimatedSwitcher without an id is a :missing_id render error" do
      tree = Widget.new("AnimatedSwitcher", [], [save()])
      assert {:ok, _} = validate(tree)

      assert {:error, [%{reason: :missing_id, field: :id, path: []}]} =
               HTMLRenderer.render(tree, [])
    end
  end

  # Gives the child of the `i`-th widget its own id.
  defp rename(%Widget{children: [child]} = widget, i),
    do: %{widget | children: [%{child | id: "save-#{i}"}]}

  describe "accessibility: role, name and state (1.3.1, 4.1.2)" do
    test "each widget is :generic and keeps a child's role, name and state" do
      for tree <- each_widget(save(disabled: true)) do
        [outer, button] = nodes(tree)

        assert outer.type == tree.type
        assert outer.role == :generic
        assert outer.name == nil
        assert outer.hidden == false

        assert button.role == :button, tree.type
        assert button.name == "Save", tree.type
        assert button.state == %{disabled: true}, tree.type
        assert button.hidden == false, tree.type
      end
    end

    test "the child's node equals the node it has outside the widget" do
      [plain] = nodes(save())

      for tree <- each_widget(save()) do
        [_outer, button] = nodes(tree)
        assert Map.drop(button, [:path]) == Map.drop(plain, [:path]), tree.type
      end
    end

    test "assert_accessible/1 passes in every state" do
      states =
        [
          container(color: :primary, padding: 8),
          opacity(opacity: 0),
          opacity(opacity: 1),
          opacity(opacity: 1, decorative: true),
          opacity(opacity: 0, decorative: true),
          opacity(opacity: 0.5, decorative: true),
          opacity(opacity: 1, decorative: false),
          switcher([], [Widget.new("Button", id: "a", label: "Save")]),
          switcher([], [Widget.new("Button", id: "b", label: "Save")])
        ]

      for tree <- states do
        assert assert_accessible(test_state(tree)), inspect(tree.props)
      end
    end

    test "assert_accessible/1 passes with a hotkey child in every state" do
      child = save(action: "save", events: [on_press: "save"])

      for tree <- [
            container([], [child]),
            opacity([opacity: 1], [child]),
            opacity([opacity: 0], [child]),
            opacity([decorative: true], [child]),
            switcher([], [child])
          ] do
        assert assert_accessible(test_state(tree), keymap: keymap())
      end
    end
  end

  describe "accessibility: hidden content (1.3.1, 4.1.2)" do
    test "opacity: 0 or decorative: true hides the whole subtree" do
      deep = Widget.new("Column", [], [save(), Widget.new("Text", [], ["Note"])])

      for props <- [
            [opacity: 0],
            [opacity: 0.0],
            [decorative: true],
            [opacity: 0.5, decorative: true]
          ] do
        tree = opacity(props, [deep])
        all = nodes(tree)
        assert length(all) == 4
        assert Enum.all?(all, & &1.hidden), inspect(props)

        assert WidgetDef.hidden?(AnimatedOpacity.__widget_def__(), tree), inspect(props)
        assert {:error, :not_focusable} = TestRenderer.focus(test_state(tree), "save")
      end
    end

    test "opacity: 1 without decorative is exposed and focusable" do
      tree = opacity(opacity: 1)
      refute Enum.any?(nodes(tree), & &1.hidden)
      refute WidgetDef.hidden?(AnimatedOpacity.__widget_def__(), tree)
      assert {:ok, state} = TestRenderer.focus(test_state(tree), "save")
      assert TestRenderer.focused(state) == "save"
    end

    test "AnimatedContainer and AnimatedSwitcher never hide their child" do
      for tree <- [container(), switcher()] do
        refute Enum.any?(nodes(tree), & &1.hidden), tree.type
        assert {:ok, _} = TestRenderer.focus(test_state(tree), "save")
      end
    end
  end

  describe "accessibility: keyboard and focus (2.1.1, 2.1.2, 2.4.3, 2.4.7)" do
    test "no widget adds a focus stop: no tabindex, except the switcher's -1" do
      for tree <- [container(), opacity(opacity: 1), opacity(opacity: 0)] do
        html = html!(tree)
        refute html =~ "tabindex", tree.type
      end

      html = html!(switcher())
      assert [{"div", _, _}] = Floki.find(Floki.parse_fragment!(html), "[tabindex]")

      assert html |> Floki.parse_fragment!() |> Floki.attribute("[tabindex]", "tabindex") == [
               "-1"
             ]

      assert html |> root() |> Floki.attribute("tabindex") == ["-1"]
    end

    test "a focusable child keeps its own element, so it stays in the Tab order" do
      plain = html!(save())

      for tree <- each_widget(save()) do
        assert html!(tree) =~ plain, tree.type
      end
    end
  end

  describe "accessibility: hotkeys (2.1.4)" do
    test "a child's hotkey renders the same inside and outside each widget" do
      child = save(action: "save", events: [on_press: "save"])

      button = fn html ->
        html |> Floki.parse_fragment!() |> Floki.find("button#save") |> Floki.raw_html()
      end

      plain = html!(child, keymap: keymap())
      assert plain =~ ~s(aria-keyshortcuts="Alt+S")
      assert plain =~ "<kbd"

      for tree <- [container([], [child]), opacity([opacity: 1], [child]), switcher([], [child])] do
        html = html!(tree, keymap: keymap())
        assert html =~ plain, tree.type
        assert button.(html) == button.(plain), tree.type
      end
    end
  end

  describe "accessibility: status changes (4.1.3)" do
    test "the widgets add no live region and render the new child in the same render" do
      child = &Widget.new("Button", id: &1, label: "Panel #{&1}")

      for tree <- each_widget(save()) ++ [switcher([], [child.("b")])] do
        html = html!(tree)
        refute html =~ "aria-live", tree.type
        refute html =~ ~s(role="status"), tree.type
        refute html =~ "aria-busy", tree.type
      end

      assert html!(switcher([], [child.("b")])) =~ "Panel b"
    end
  end

  describe "events into hidden content in a running App (D7)" do
    setup do
      conn =
        build_conn()
        |> Plug.Test.init_test_session(%{})
        |> Plug.Conn.put_req_header("accept", "text/html")

      {:ok, view, _html} = live_isolated(conn, AnimationsAppLive)
      send(view.pid, {:observe, self()})
      _ = render(view)
      {:ok, view: view}
    end

    defp warnings(log), do: length(Regex.scan(~r/AnimationsAppLive ignored a widget event/, log))

    test "a visible control works; at opacity 0 its click and hotkey are rejected as :inert", %{
      view: view
    } do
      tap(view, "save")
      assert_receive {:lvn_event, "save", %{widget_id: "save"}}

      send(view.pid, {:assign, opacity: 0})
      html = render(view)
      assert html =~ ~s(aria-hidden="true" inert)

      assert_raise ExUnit.AssertionError, ~r/hidden from assistive technology/, fn ->
        tap(view, "save")
      end

      for params <- [
            %{"lvn_widget" => "save", "lvn_event" => "on_press"},
            %{"lvn_widget" => "save", "lvn_event" => "on_press", "lvn_hotkey" => "Alt+S"}
          ] do
        log = capture_log(fn -> render_hook(view, "save", params) end)
        assert warnings(log) == 1
        assert log =~ ":inert"
      end

      refute_received {:lvn_event, _, _}
      assert_accessible(view)
    end

    test "the switcher keys its child and the box keeps its color class", %{view: view} do
      assert render(view) =~ ~s(id="panel--a")
      send(view.pid, {:assign, panel: "b", color: :primary})
      html = render(view)
      assert html =~ ~s(id="panel--b")
      refute html =~ ~s(id="panel--a")
      assert html =~ "lvn-container--primary lvn-animated"

      tap(view, "b")
      assert_receive {:lvn_event, "panel", %{widget_id: "b"}}
      assert_accessible(view)
    end
  end

  describe "single code base" do
    test "the widget modules and Animation mention no platform, CSS or HTML outside docs" do
      sources =
        ~w(animated_container animated_opacity animated_switcher)
        |> Enum.map(&"lib/live_view_native/ui/widgets/#{&1}.ex")
        |> Kernel.++(["lib/live_view_native/ui/animation.ex"])

      for file <- sources do
        code =
          file
          |> File.read!()
          |> String.replace(~r/@(module)?doc """.*?"""/s, "")
          |> String.replace(~r/@typedoc ".*?"/, "")

        refute code =~ "<div", file
        refute code =~ "class=", file
        refute code =~ ~r/\b(web|ios|android|css|html)\b/i, file
        refute code =~ "phx-", file
      end
    end
  end
end
