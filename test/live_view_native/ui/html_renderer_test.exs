defmodule LiveViewNative.UI.HTMLRendererTest do
  use ExUnit.Case, async: true

  import LiveViewNative.UI.Snapshot, only: [assert_snapshot: 2]

  alias LiveViewNative.UI.{
    Contrast,
    Diff,
    HTMLRenderer,
    Snapshot,
    TestRenderer,
    TestWidgets,
    Widget,
    WidgetTreeGen,
    Widgets
  }

  doctest HTMLRenderer
  doctest Widgets

  defp counter_tree do
    Widget.new("Column", [spacing: 16], [
      Widget.new("Text", [id: "count", font_size: 24], ["Count: 0"]),
      Widget.new("Row", [spacing: 8], [
        Widget.new("Button", id: "dec", label: "-1", variant: :outlined),
        Widget.new("Button", id: "inc", label: "+1")
      ])
    ])
  end

  defp render!(tree) do
    {:ok, state} = HTMLRenderer.render(tree, [])
    state
  end

  defp html!(tree), do: tree |> render!() |> HTMLRenderer.html()

  describe "core widgets" do
    test "core/0 returns the four definitions in order" do
      assert Widgets.core() == [
               Widgets.Column,
               Widgets.Row,
               Widgets.Text,
               Widgets.Button
             ]
    end

    test "each core definition matches its test fixture" do
      pairs = [
        {Widgets.Column, TestWidgets.Column},
        {Widgets.Row, TestWidgets.Row},
        {Widgets.Text, TestWidgets.Text},
        {Widgets.Button, TestWidgets.Button}
      ]

      for {core, fixture} <- pairs do
        assert core.__widget_def__().type == fixture.__widget_def__().type
        assert core.__widget_def__().accessibility == fixture.__widget_def__().accessibility
        assert core.__widget_def__().props == fixture.__widget_def__().props
      end
    end
  end

  describe "contract" do
    test "declares the LiveViewNative.UI.Renderer behaviour" do
      behaviours = Keyword.get_values(HTMLRenderer.module_info(:attributes), :behaviour)
      assert LiveViewNative.UI.Renderer in List.flatten(behaviours)
    end

    test "render/2 raises ArgumentError for any option" do
      tree = Widget.new("Column")

      assert_raise ArgumentError, ~r/takes no options/, fn ->
        HTMLRenderer.render(tree, foo: 1)
      end

      assert_raise ArgumentError, fn -> HTMLRenderer.render(tree, :bad) end
      assert_raise ArgumentError, fn -> HTMLRenderer.render(tree, defs: Widgets.core()) end
    end

    test "an unknown widget type is :unknown_widget_type" do
      tree = Widget.new("Column", [], [Widget.new("Divider")])

      assert {:error, [%{reason: :unknown_widget_type, path: [0]}]} =
               HTMLRenderer.render(tree, [])
    end

    test "a Button without label is :missing_required_prop" do
      assert {:error, [%{reason: :missing_required_prop, prop: :label}]} =
               HTMLRenderer.render(Widget.new("Button"), [])
    end

    test "a Button with a child is :children_not_allowed at its path" do
      tree =
        Widget.new("Column", [], [
          Widget.new("Text", [], ["a"]),
          Widget.new("Row", [], [Widget.new("Button", [label: "Go"], ["extra"])])
        ])

      assert {:error, [error]} = HTMLRenderer.render(tree, [])
      assert %{path: [1, 0], field: :children, reason: :children_not_allowed} = error
      assert error.message =~ ":label"
      refute Map.has_key?(error, :prop)

      nested = Widget.new("Button", [label: "Go"], [Widget.new("Text", [], ["x"])])

      assert {:error, [%{reason: :children_not_allowed, path: []}]} =
               HTMLRenderer.render(nested, [])
    end

    test "a Button with a blank label is :blank_label, so no button lacks a name (4.1.2)" do
      for label <- ["", " ", "\n\t "] do
        assert {:error, [error]} = HTMLRenderer.render(Widget.new("Button", label: label), [])
        assert %{path: [], field: :props, reason: :blank_label, prop: :label} = error
        assert error.message =~ ":label"
      end

      tree = Widget.new("Row", [], [Widget.new("Button", [label: ""], ["x"])])

      assert {:error,
              [
                %{reason: :blank_label, path: [0]},
                %{reason: :children_not_allowed, path: [0]}
              ]} = HTMLRenderer.render(tree, [])

      assert {:ok, _} = HTMLRenderer.render(Widget.new("Button", label: " ok "), [])
    end

    test "duplicate widget ids are rejected, so id attributes stay unique (4.1.1)" do
      tree =
        Widget.new("Column", [], [
          Widget.new("Text", [id: "a"], ["x"]),
          Widget.new("Button", id: "a", label: "y")
        ])

      assert {:error, [%{reason: :duplicate_id}]} = HTMLRenderer.render(tree, [])
    end

    test "ops that blank a Button's label are :invalid_tree and keep the state" do
      state = render!(Widget.new("Column", [], [Widget.new("Button", label: "Go")]))
      before = HTMLRenderer.html(state)
      ops = [{:update, [0], %{props: %{set: %{label: "  "}, unset: []}}}]

      assert {:error, %{reason: :invalid_tree, errors: [%{reason: :blank_label, path: [0]}]}} =
               HTMLRenderer.apply_ops(state, ops)

      assert HTMLRenderer.html(state) == before
    end

    test "a Button that lacks label and has children reports only the missing label" do
      assert {:error, [%{reason: :missing_required_prop}]} =
               HTMLRenderer.render(Widget.new("Button", [], ["x"]), [])
    end

    test "the state keeps the tree as given, html/1 shows defaults" do
      tree = Widget.new("Button", label: "Save")
      state = render!(tree)
      assert state.tree == tree
      assert HTMLRenderer.html(state) =~ "lvn-button--filled"
    end

    test "render_to_string/1 returns the html or the error" do
      assert {:ok, html} = HTMLRenderer.render_to_string(counter_tree())
      assert html == html!(counter_tree())
      assert {:error, [_ | _]} = HTMLRenderer.render_to_string(Widget.new("Nope"))
    end

    test "stylesheet_path/0 points at the stylesheet" do
      path = HTMLRenderer.stylesheet_path()
      assert String.ends_with?(path, "priv/static/live_view_native_ui.css")
      assert File.regular?(path)
    end
  end

  describe "events" do
    defp bound_counter_tree do
      Widget.new("Column", [spacing: 16], [
        Widget.new("Text", [id: "count", font_size: 24], ["Count: 0"]),
        Widget.new("Row", [spacing: 8], [
          Widget.new("Button",
            id: "dec",
            label: "-1",
            variant: :outlined,
            events: [on_press: "dec"]
          ),
          Widget.new("Button", id: "inc", label: "+1", events: [on_press: "inc"])
        ])
      ])
    end

    defp attribute_names(html) do
      html
      |> Floki.parse_fragment!()
      |> Floki.find("*")
      |> Enum.flat_map(fn {_tag, attrs, _children} -> Enum.map(attrs, &elem(&1, 0)) end)
      |> Enum.uniq()
    end

    test "a bound on_press emits phx-click and the two phx-value attributes in order" do
      tree = Widget.new("Button", id: "inc", label: "+", events: [on_press: "inc"])

      assert HTMLRenderer.render_to_string(tree) ==
               {:ok,
                ~s(<button id="inc" class="lvn-button lvn-button--filled" type="button" ) <>
                  ~s(phx-click="inc" phx-value-lvn_widget="inc" phx-value-lvn_event="on_press">+</button>)}
    end

    test "the phx attributes come after style" do
      tree = Widget.new("Button", id: "w", label: "W", width: 32, events: [on_press: "go"])

      assert html!(tree) ==
               ~s(<button id="w" class="lvn-button lvn-button--filled" type="button" ) <>
                 ~s(style="width:2rem" phx-click="go" phx-value-lvn_widget="w" ) <>
                 ~s(phx-value-lvn_event="on_press">W</button>)
    end

    test "a disabled Button emits disabled and no phx- attribute (4.1.2)" do
      tree =
        Widget.new("Button", id: "inc", label: "+", disabled: true, events: [on_press: "inc"])

      assert {:ok, html} = HTMLRenderer.render_to_string(tree)

      assert html ==
               ~s(<button id="inc" class="lvn-button lvn-button--filled" type="button" disabled>+</button>)

      refute html =~ "phx-"
    end

    test "a widget with events and no id is :missing_id" do
      tree = Widget.new("Button", label: "+", events: [on_press: "inc"])

      assert {:error, [%{reason: :missing_id, field: :events, path: []} = error]} =
               HTMLRenderer.render_to_string(tree)

      assert error.message =~ "set :id"

      nested = Widget.new("Column", [], [Widget.new("Text", [], ["a"]), tree])

      assert {:error, [%{reason: :missing_id, field: :events, path: [1]}]} =
               HTMLRenderer.render(nested, [])
    end

    test ":missing_id comes after the Button checks of the same node" do
      tree =
        Widget.new("Row", [], [
          Widget.new("Button", [label: " ", events: [on_press: "x"]], ["child"])
        ])

      assert {:error,
              [
                %{reason: :blank_label, path: [0]},
                %{reason: :children_not_allowed, path: [0]},
                %{reason: :missing_id, path: [0]}
              ]} = HTMLRenderer.render(tree, [])
    end

    test "an undeclared event is :unknown_event" do
      tree = Widget.new("Text", [id: "t", events: [on_press: "x"]], ["a"])

      assert {:error, [%{reason: :unknown_event, event: :on_press}]} =
               HTMLRenderer.render(tree, [])
    end

    test "handler names and ids are HTML-escaped" do
      tree = Widget.new("Button", id: ~s(x"y), label: "Go", events: [on_press: ~s(a"b<c&d)])
      html = html!(tree)

      assert html =~ ~s(phx-click="a&quot;b&lt;c&amp;d")
      assert html =~ ~s(phx-value-lvn_widget="x&quot;y")
      assert_snapshot(html, "button_event_escaping")
    end

    test "the label stays the button's only text (2.5.3)" do
      html = html!(bound_counter_tree())
      doc = Floki.parse_fragment!(html)

      assert doc |> Floki.find("#inc") |> Floki.text() == "+1"
      assert doc |> Floki.find("#dec") |> Floki.text() == "-1"
    end

    test "binding adds no role, aria, tabindex, key, pointer-down or hotkey attribute" do
      html = html!(bound_counter_tree())
      names = attribute_names(html)

      assert "phx-click" in names

      for name <-
            ~w(role tabindex onclick phx-keydown phx-keyup phx-key phx-window-keydown
               phx-mousedown phx-pointerdown phx-touchstart accesskey aria-keyshortcuts) do
        refute name in names, name
      end

      refute Enum.any?(names, &String.starts_with?(&1, "aria-"))
    end

    test "bound buttons are native buttons in pre-order (2.1.1, 2.4.3)" do
      doc = bound_counter_tree() |> html!() |> Floki.parse_fragment!()
      buttons = Floki.find(doc, "button")

      assert Enum.flat_map(buttons, &Floki.attribute(&1, "id")) == ["dec", "inc"]

      for button <- buttons do
        assert Floki.attribute(button, "type") == ["button"]
      end
    end

    test "the HTML equals the unbound HTML plus the phx attributes" do
      unbound = html!(counter_tree())

      bound =
        bound_counter_tree()
        |> html!()
        |> String.replace(~r/ phx-[a-z_-]+="[^"]*"/, "")

      assert bound == unbound
    end

    test "TestRenderer keeps events unchanged" do
      tree = Widget.new("Button", id: "inc", label: "+", events: [on_press: "inc"])
      assert {:ok, state} = TestRenderer.render(tree, [])
      assert state.tree.events == %{on_press: "inc"}
    end
  end

  describe "snapshots" do
    test "text" do
      assert_snapshot(html!(Widget.new("Text", [], ["Hello"])), "text")
    end

    test "text with font_size" do
      assert_snapshot(html!(Widget.new("Text", [font_size: 20], ["Hello"])), "text_font_size")
    end

    test "empty column" do
      assert_snapshot(html!(Widget.new("Column")), "column_empty")
    end

    test "column with spacing" do
      tree = Widget.new("Column", [spacing: 8], [Widget.new("Text", [], ["a"]), "b"])
      assert_snapshot(html!(tree), "column_spacing")
    end

    test "row with spacing" do
      tree = Widget.new("Row", [spacing: 12], [Widget.new("Text", [], ["a"]), "b"])
      assert_snapshot(html!(tree), "row_spacing")
    end

    test "filled button" do
      assert_snapshot(
        html!(Widget.new("Button", label: "Save", variant: :filled)),
        "button_filled"
      )
    end

    test "outlined button" do
      tree = Widget.new("Button", label: "Cancel", variant: :outlined)
      assert_snapshot(html!(tree), "button_outlined")
    end

    test "disabled button" do
      assert_snapshot(
        html!(Widget.new("Button", label: "Save", disabled: true)),
        "button_disabled"
      )
    end

    test "button with width" do
      assert_snapshot(html!(Widget.new("Button", label: "Save", width: 120)), "button_width")
    end

    test "keyed widgets" do
      tree =
        Widget.new("Column", [id: "main"], [
          Widget.new("Text", [id: "title"], ["Title"]),
          Widget.new("Button",
            id: "go",
            label: "Go",
            variant: :outlined,
            disabled: true,
            width: 100.0
          )
        ])

      assert_snapshot(html!(tree), "keyed")
    end

    test "escaping" do
      tree =
        Widget.new("Column", [id: ~s(<&"'>)], [
          Widget.new("Text", [], [~s(<&"'>)]),
          Widget.new("Button", label: ~s(<&"'>))
        ])

      html = html!(tree)
      refute html =~ ~s(<&)
      assert_snapshot(html, "escaping")
    end

    test "counter" do
      assert_snapshot(html!(counter_tree()), "counter")
    end

    test "rendering the same tree twice is byte-identical" do
      assert html!(counter_tree()) === html!(counter_tree())

      for tree <- WidgetTreeGen.core_trees(7, 20) do
        assert html!(tree) === html!(tree)
      end
    end

    test "sizes are n/16 rem with at most 4 decimals" do
      assert HTMLRenderer.__rem__(16) == "1"
      assert HTMLRenderer.__rem__(20) == "1.25"
      assert HTMLRenderer.__rem__(8) == "0.5"
      assert HTMLRenderer.__rem__(1) == "0.0625"
      assert HTMLRenderer.__rem__(1000) == "62.5"
      assert HTMLRenderer.__rem__(20.5) in ["1.2812", "1.2813"]
      assert HTMLRenderer.__rem__(0) == "0"
      assert HTMLRenderer.__rem__(-0.0) == "0"
      assert HTMLRenderer.__rem__(-8) == "-0.5"
    end
  end

  describe "round trip" do
    test "apply_ops(render(old), diff(old, new)) gives the html of render(new)" do
      pairs = WidgetTreeGen.core_pairs(707, 200)
      assert length(pairs) == 200

      for {old, new} <- pairs do
        {:ok, state} = HTMLRenderer.render(old, [])
        {:ok, expected} = HTMLRenderer.render(new, [])

        assert {:ok, patched} = HTMLRenderer.apply_ops(state, Diff.diff(old, new)),
               "seed 707: apply_ops failed\nold: #{inspect(old)}\nnew: #{inspect(new)}"

        assert HTMLRenderer.html(patched) == HTMLRenderer.html(expected),
               "seed 707: html differs\nold: #{inspect(old)}\nnew: #{inspect(new)}"

        assert patched.tree == new
      end
    end
  end

  describe "identity" do
    defp abc(order, b_label \\ "B") do
      labels = %{"a" => "A", "b" => b_label, "c" => "C"}
      Widget.new("Column", [], Enum.map(order, &Widget.new("Button", id: &1, label: labels[&1])))
    end

    defp button_ids(html) do
      html
      |> Floki.parse_fragment!()
      |> Floki.find("button")
      |> Enum.map(fn node -> node |> Floki.attribute("id") |> List.first() end)
    end

    test "a :move keeps exactly one element with the id, at its new position" do
      old = abc(~w(a b c))
      new = abc(~w(c a b))
      ops = Diff.diff(old, new)
      assert Enum.any?(ops, &match?({:move, _, _, _}, &1))

      {:ok, state} = HTMLRenderer.apply_ops(render!(old), ops)
      doc = Floki.parse_fragment!(HTMLRenderer.html(state))
      assert length(Floki.find(doc, "#b")) == 1
      assert button_ids(HTMLRenderer.html(state)) == ~w(c a b)
    end

    test "an :update keeps exactly one element with the id, at the same position" do
      old = abc(~w(a b c))
      new = abc(~w(a b c), "Bee")
      ops = Diff.diff(old, new)
      assert Enum.any?(ops, &match?({:update, _, _}, &1))

      {:ok, state} = HTMLRenderer.apply_ops(render!(old), ops)
      doc = Floki.parse_fragment!(HTMLRenderer.html(state))
      assert [b] = Floki.find(doc, "#b")
      assert Floki.text(b) == "Bee"
      assert button_ids(HTMLRenderer.html(state)) == ~w(a b c)
    end

    test "a :move plus an :update keeps the id at the new position" do
      old = abc(~w(a b c))
      new = abc(~w(c a b), "Bee")
      {:ok, state} = HTMLRenderer.apply_ops(render!(old), Diff.diff(old, new))
      doc = Floki.parse_fragment!(HTMLRenderer.html(state))
      assert [b] = Floki.find(doc, "#b")
      assert Floki.text(b) == "Bee"
      assert Enum.find_index(button_ids(HTMLRenderer.html(state)), &(&1 == "b")) == 2
    end
  end

  describe "errors" do
    setup do
      state = render!(Widget.new("Column", [], [Widget.new("Button", label: "Go")]))
      %{state: state}
    end

    test "a bad op returns an error and leaves the state unchanged", %{state: state} do
      before = HTMLRenderer.html(state)

      assert {:error, %{reason: :index_out_of_range, index: 0}} =
               HTMLRenderer.apply_ops(state, [{:remove, [99]}])

      assert HTMLRenderer.html(state) == before
    end

    test "ops that give a Button a child are :invalid_tree", %{state: state} do
      before = HTMLRenderer.html(state)

      assert {:error, error} = HTMLRenderer.apply_ops(state, [{:insert, [0, 0], "x"}])

      assert %{
               op: nil,
               index: nil,
               reason: :invalid_tree,
               errors: [%{reason: :children_not_allowed, path: [0]}]
             } = error

      assert error.message =~ "the ops produce an invalid tree: "
      assert HTMLRenderer.html(state) == before
    end

    test "ops that remove a required prop are :invalid_tree", %{state: state} do
      ops = [{:update, [0], %{props: %{set: %{}, unset: [:label]}}}]

      assert {:error, %{reason: :invalid_tree, errors: [%{reason: :missing_required_prop}]}} =
               HTMLRenderer.apply_ops(state, ops)
    end

    test "invalid ops values never raise", %{state: state} do
      before = HTMLRenderer.html(state)

      for ops <- [nil, :x, [:x], [{:remove, [99]}], [{:insert}], [{:remove, [0]} | :tail], "ops"] do
        assert {:error, _} = HTMLRenderer.apply_ops(state, ops)
      end

      assert HTMLRenderer.html(state) == before
    end
  end

  describe "accessibility" do
    # Derives what a browser exposes from the HTML alone, in pre-order.
    defp read_accessibility(html) do
      html
      |> Floki.parse_fragment!()
      |> Enum.flat_map(&read_node/1)
    end

    defp read_node(text) when is_binary(text), do: []

    defp read_node({"button", attrs, children}) do
      [
        %{
          type: "Button",
          role: :button,
          name: Floki.text(children),
          state: %{disabled: List.keymember?(attrs, "disabled", 0)}
        }
      ]
    end

    defp read_node({tag, attrs, children} = node) do
      classes = node |> Floki.attribute("class") |> List.first("") |> String.split()

      info =
        cond do
          tag == "span" and "lvn-text" in classes ->
            name =
              case Enum.filter(children, &is_binary/1) do
                [] -> nil
                texts -> Enum.join(texts, " ")
              end

            %{type: "Text", role: :text, name: name, state: %{}}

          tag == "div" and "lvn-column" in classes ->
            %{type: "Column", role: :generic, name: nil, state: %{}}

          tag == "div" and "lvn-row" in classes ->
            %{type: "Row", role: :generic, name: nil, state: %{}}

          true ->
            flunk("unexpected element #{inspect({tag, attrs})}")
        end

      [info | Enum.flat_map(children, &read_node/1)]
    end

    defp declared(tree) do
      {:ok, state} = TestRenderer.render(tree, defs: Widgets.core())
      info = TestRenderer.accessibility(state)

      for entry <- info do
        assert entry.value == nil
        assert entry.hidden == false
      end

      Enum.map(info, &Map.take(&1, [:type, :role, :name, :state]))
    end

    defp buttons_in_tree(%Widget{type: "Button"} = button), do: [button]

    defp buttons_in_tree(%Widget{children: children}),
      do: Enum.flat_map(children, &buttons_in_tree/1)

    defp buttons_in_tree(_text), do: []

    test "role, name and state read from the HTML match the declarations" do
      trees = [counter_tree() | WidgetTreeGen.core_trees(59, 50)]

      for tree <- trees do
        assert read_accessibility(html!(tree)) == declared(tree), "tree: #{inspect(tree)}"
      end
    end

    test "the counter tree exposes the expected roles and names" do
      assert read_accessibility(html!(counter_tree())) == [
               %{type: "Column", role: :generic, name: nil, state: %{}},
               %{type: "Text", role: :text, name: "Count: 0", state: %{}},
               %{type: "Row", role: :generic, name: nil, state: %{}},
               %{type: "Button", role: :button, name: "-1", state: %{disabled: false}},
               %{type: "Button", role: :button, name: "+1", state: %{disabled: false}}
             ]
    end

    test "snapshots have no redundant ARIA, tabindex, key handlers or hotkeys" do
      snapshots = Snapshot.all()
      assert length(snapshots) >= 12

      for {name, html} <- snapshots do
        refute html =~ "role=", name
        refute html =~ "aria-label", name
        refute html =~ "tabindex", name
        refute html =~ "onkey", name
        refute html =~ "accesskey", name
        refute html =~ "aria-keyshortcuts", name

        doc = Floki.parse_fragment!(html)

        for button <- Floki.find(doc, "button") do
          assert Floki.attribute(button, "type") == ["button"], name
        end

        for node <- Floki.find(doc, "[style]"), style <- Floki.attribute(node, "style") do
          assert style =~ ~r/^(font-size|width|--lvn-spacing):-?\d+(\.\d+)?rem$/,
                 "#{name}: #{style}"
        end
      end
    end

    test "generated output has no ARIA, tabindex, key handlers or non-rem sizes" do
      for tree <- WidgetTreeGen.core_trees(61, 50) do
        html = html!(tree)

        for forbidden <- ["role=", "aria-", "tabindex", "onkey", "accesskey"] do
          refute html =~ forbidden
        end

        for node <- html |> Floki.parse_fragment!() |> Floki.find("[style]"),
            style <- Floki.attribute(node, "style") do
          assert style =~ ~r/^(font-size|width|--lvn-spacing):-?\d+(\.\d+)?rem$/
        end
      end
    end

    test "every Button's text equals its label, in pre-order" do
      for tree <- [counter_tree() | WidgetTreeGen.core_trees(59, 50)] do
        buttons = buttons_in_tree(tree)
        elements = tree |> html!() |> Floki.parse_fragment!() |> Floki.find("button")

        assert length(buttons) == length(elements)

        for {button, element} <- Enum.zip(buttons, elements) do
          assert Floki.text(element) == button.props.label
        end
      end
    end

    test "button order in the counter follows the widget tree" do
      ids =
        counter_tree()
        |> html!()
        |> Floki.parse_fragment!()
        |> Floki.find("button")
        |> Enum.flat_map(&Floki.attribute(&1, "id"))

      assert ids == Enum.map(buttons_in_tree(counter_tree()), & &1.id)
    end

    test "enabled buttons are native buttons, disabled ones carry disabled" do
      html =
        html!(
          Widget.new("Row", [], [
            Widget.new("Button", label: "On"),
            Widget.new("Button", label: "Off", disabled: true)
          ])
        )

      assert [on, off] = html |> Floki.parse_fragment!() |> Floki.find("button")
      assert Floki.attribute(on, "type") == ["button"]
      assert Floki.attribute(on, "disabled") == []
      assert Floki.attribute(off, "type") == ["button"]
      assert Floki.attribute(off, "disabled") != []
    end
  end

  describe "stylesheet" do
    setup do
      %{css: File.read!(HTMLRenderer.stylesheet_path())}
    end

    defp rule(css, selector) do
      pattern = ~r/(?:^|\n)#{Regex.escape(selector)}\s*\{([^}]*)\}/

      case Regex.run(pattern, css, capture: :all_but_first) do
        [body] -> body
        nil -> flunk("no rule for #{selector}")
      end
    end

    test "defines every class from the mapping", %{css: css} do
      for class <-
            ~w(lvn-column lvn-row lvn-text lvn-button lvn-button--filled lvn-button--outlined) do
        assert css =~ ~r/\.#{class}\s*\{/, class
      end
    end

    test "focus is visible (2.4.7)", %{css: css} do
      body = rule(css, ".lvn-button:focus-visible")

      assert [width] =
               Regex.run(
                 ~r/outline:\s*(\d+(?:\.\d+)?)px\s+solid\s+var\(--lvn-color-focus\)/,
                 body,
                 capture: :all_but_first
               )

      assert String.to_float(if(width =~ ".", do: width, else: width <> ".0")) >= 2
      assert body =~ ~r/outline-offset:/
      refute css =~ ~r/outline:\s*(none|0)\b/
    end

    test "disabled is not shown by color alone (1.4.1)", %{css: css} do
      body = rule(css, ".lvn-button:disabled")
      assert body =~ ~r/border-style:\s*dashed/
      assert body =~ ~r/cursor:\s*not-allowed/
    end

    test "text resizes (1.4.4)", %{css: css} do
      refute css =~ ~r/font-size:\s*[\d.]+px/
      body = rule(css, ".lvn-button")
      refute body =~ ~r/(^|[\s;{])height\s*:/
      assert body =~ ~r/font-size:\s*max\(1rem/
    end

    test "content reflows (1.4.10)", %{css: css} do
      assert rule(css, ".lvn-row") =~ ~r/flex-wrap:\s*wrap/
      assert rule(css, ".lvn-button") =~ ~r/max-width:\s*100%/
      assert rule(css, ".lvn-column") =~ ~r/gap:\s*var\(--lvn-spacing,\s*0\)/
      assert rule(css, ".lvn-row") =~ ~r/gap:\s*var\(--lvn-spacing,\s*0\)/
    end

    test "buttons have a visible border in both variants", %{css: css} do
      body = rule(css, ".lvn-button")
      assert body =~ ~r/border-style:\s*solid/
      assert body =~ ~r/border-width:\s*\d/
      assert rule(css, ".lvn-button--filled") =~ ~r/border-color:\s*var\(--lvn-color-primary\)/
      assert rule(css, ".lvn-button--outlined") =~ ~r/border-color:\s*var\(--lvn-color-border\)/
    end

    test "text contrast is at least 4.5:1 (1.4.3)", %{css: css} do
      c = Contrast.colors(css)

      assert Map.keys(c) |> Enum.sort() ==
               Enum.sort(~w(--lvn-color-text --lvn-color-background --lvn-color-primary
                 --lvn-color-on-primary --lvn-color-border --lvn-color-focus))

      assert Contrast.ratio(c["--lvn-color-text"], c["--lvn-color-background"]) >= 4.5
      assert Contrast.ratio(c["--lvn-color-on-primary"], c["--lvn-color-primary"]) >= 4.5
      assert Contrast.ratio(c["--lvn-color-primary"], c["--lvn-color-background"]) >= 4.5
    end

    test "non-text contrast is at least 3:1 (1.4.11)", %{css: css} do
      c = Contrast.colors(css)
      assert Contrast.ratio(c["--lvn-color-focus"], c["--lvn-color-background"]) >= 3.0
      assert Contrast.ratio(c["--lvn-color-border"], c["--lvn-color-background"]) >= 3.0
      assert Contrast.ratio(c["--lvn-color-primary"], c["--lvn-color-background"]) >= 3.0
    end

    test "the contrast helper follows the WCAG formula" do
      assert_in_delta Contrast.ratio("#000000", "#ffffff"), 21.0, 0.001
      assert_in_delta Contrast.ratio("#ffffff", "#ffffff"), 1.0, 0.001
      assert_in_delta Contrast.ratio("#767676", "#ffffff"), 4.54, 0.01
    end
  end
end
