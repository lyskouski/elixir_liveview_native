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
    test "core/0 returns the forty definitions in order" do
      assert Widgets.core() == [
               Widgets.Column,
               Widgets.Row,
               Widgets.Text,
               Widgets.Button,
               Widgets.Container,
               Widgets.Padding,
               Widgets.Center,
               Widgets.Align,
               Widgets.SizedBox,
               Widgets.Spacer,
               Widgets.Expanded,
               Widgets.Flexible,
               Widgets.Stack,
               Widgets.Positioned,
               Widgets.Wrap,
               Widgets.ScrollView,
               Widgets.ListView,
               Widgets.GridView,
               Widgets.Adaptive,
               Widgets.AdaptiveLayout,
               Widgets.SafeArea,
               Widgets.RichText,
               Widgets.Span,
               Widgets.Image,
               Widgets.Icon,
               Widgets.ElevatedButton,
               Widgets.TextButton,
               Widgets.OutlinedButton,
               Widgets.IconButton,
               Widgets.FloatingActionButton,
               Widgets.TextField,
               Widgets.Checkbox,
               Widgets.Switch,
               Widgets.Radio,
               Widgets.Slider,
               Widgets.Dropdown,
               Widgets.DropdownItem,
               Widgets.DatePicker,
               Widgets.Form,
               Widgets.Theme,
               Widgets.Scaffold,
               Widgets.AppBar,
               Widgets.TabBar,
               Widgets.Tab,
               Widgets.BottomNavigationBar,
               Widgets.Drawer,
               Widgets.NavigationItem,
               Widgets.Dialog,
               Widgets.DialogAction,
               Widgets.BottomSheet,
               Widgets.Snackbar,
               Widgets.Tooltip,
               Widgets.Card,
               Widgets.ListTile,
               Widgets.Divider,
               Widgets.Chip,
               Widgets.Badge,
               Widgets.Avatar,
               Widgets.LinearProgress,
               Widgets.CircularProgress,
               Widgets.AnimatedContainer,
               Widgets.AnimatedOpacity,
               Widgets.AnimatedSwitcher,
               Widgets.GestureDetector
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
      # "Divider" was used here until R-032 made it a core widget.
      tree = Widget.new("Column", [], [Widget.new("Ornament")])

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
      # The R-061 hotkey snapshots carry aria-keyshortcuts on purpose; the
      # "hotkeys" describe block checks them. The R-029 theme snapshots
      # carry theme tokens in style on purpose; widgets/theme_test.exs runs
      # the same ARIA checks on them.
      snapshots =
        Enum.reject(Snapshot.all(), fn {name, _html} ->
          String.starts_with?(name, "button_hotkey") or String.starts_with?(name, "theme_")
        end)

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

  describe "hotkeys" do
    alias LiveViewNative.UI.Action
    alias LiveViewNative.UI.Action.{Hotkey, Keymap}

    defp keymap!(actions) do
      {:ok, keymap} = Keymap.new(Enum.map(actions, &Action.new!/1))
      keymap
    end

    defp save_keymap, do: keymap!([[id: :save, label: "Save", hotkeys: %{web: "Ctrl+S"}]])

    defp save_button(opts \\ []) do
      Widget.new(
        "Button",
        Keyword.merge(
          [id: "save", label: "Save", action: "save", events: [on_press: "save"]],
          opts
        )
      )
    end

    defp hotkey_html!(tree, keymap) do
      {:ok, state} = HTMLRenderer.render(tree, keymap: keymap)
      HTMLRenderer.html(state)
    end

    # The text a screen reader uses for the accessible name: every text node
    # outside `aria-hidden="true"` subtrees.
    defp accessible_text(html) do
      html
      |> Floki.parse_fragment!()
      |> Floki.find("button")
      |> Enum.map(fn button ->
        button
        |> Floki.filter_out("[aria-hidden=true]")
        |> Floki.text()
      end)
    end

    defp every_modifier_subset do
      Hotkey.modifiers()
      |> Enum.reduce([[]], fn mod, acc -> acc ++ Enum.map(acc, &(&1 ++ [mod])) end)
    end

    @tag :hotkey_snapshot
    test "a Button with an action renders aria-keyshortcuts and the hint (snapshot)" do
      html = hotkey_html!(save_button(), save_keymap())

      assert html ==
               ~s(<button id="save" class="lvn-button lvn-button--filled" type="button" ) <>
                 ~s(aria-keyshortcuts="Control+S" phx-click="save" phx-value-lvn_widget="save" ) <>
                 ~s(phx-value-lvn_event="on_press">Save<kbd class="lvn-hotkey" ) <>
                 ~s(aria-hidden="true">Ctrl+S</kbd></button>)

      assert_snapshot(html, "button_hotkey")
    end

    test "aria-keyshortcuts comes after style and before phx-click" do
      html = hotkey_html!(save_button(width: 120), save_keymap())

      assert html =~
               ~s(style="width:7.5rem" aria-keyshortcuts="Control+S" phx-click="save")
    end

    @tag :hotkey_snapshot
    test "a disabled action or button keeps the hotkey and has no phx attribute (snapshot)" do
      disabled_action =
        keymap!([[id: :save, label: "Save", enabled: false, hotkeys: %{web: "Ctrl+S"}]])

      # `enabled: false` is applied by LiveViewNative.UI.App (A4) as
      # `disabled: true`; the renderer output is the same for both.
      html = hotkey_html!(save_button(disabled: true), save_keymap())
      assert html == hotkey_html!(save_button(disabled: true), disabled_action)

      assert [{"button", attrs, _}] = Floki.parse_fragment!(html)
      assert {"disabled", "disabled"} in attrs or List.keymember?(attrs, "disabled", 0)
      assert {"aria-keyshortcuts", "Control+S"} in attrs
      refute Enum.any?(attrs, fn {name, _} -> String.starts_with?(name, "phx-") end)
      assert html =~ ~s(<kbd class="lvn-hotkey" aria-hidden="true">Ctrl+S</kbd>)

      assert_snapshot(html, "button_hotkey_disabled")
    end

    @tag :hotkey_snapshot
    test "a turned-off hotkey emits neither aria-keyshortcuts nor the hint (snapshot)" do
      {:ok, keymap} = Keymap.disable(save_keymap(), :save, :web)
      html = hotkey_html!(save_button(), keymap)

      refute html =~ "aria-keyshortcuts"
      refute html =~ "lvn-hotkey"
      refute html =~ "<kbd"

      # The same bytes as the button without an action.
      assert html ==
               html!(Widget.new("Button", id: "save", label: "Save", events: [on_press: "save"]))

      assert_snapshot(html, "button_hotkey_off")
    end

    test "a remapped hotkey shows the new hotkey in both places" do
      {:ok, keymap} = Keymap.remap(save_keymap(), :save, :web, "Ctrl+Shift+S")
      html = hotkey_html!(save_button(), keymap)

      assert html =~ ~s(aria-keyshortcuts="Control+Shift+S")
      assert html =~ ~s(<kbd class="lvn-hotkey" aria-hidden="true">Ctrl+Shift+S</kbd>)
      refute html =~ ~s("Control+S")
    end

    test "an action with no :web hotkey renders like a button without action" do
      keymap = keymap!([[id: :save, label: "Save", hotkeys: %{macos: "Cmd+S"}]])
      refute hotkey_html!(save_button(), keymap) =~ "aria-keyshortcuts"
    end

    @tag :hotkey_snapshot
    test "hotkey text and aria value are HTML-escaped (snapshot)" do
      keymap =
        keymap!([
          [id: :quote, label: "Quote", hotkeys: %{web: "Ctrl+'"}],
          [id: :backslash, label: "Backslash", hotkeys: %{web: "Ctrl+\\"}],
          [id: :backquote, label: "Backquote", hotkeys: %{web: "Ctrl+`"}]
        ])

      tree =
        Widget.new("Row", [], [
          Widget.new("Button", id: "q", label: "Quote", action: "quote", events: [on_press: "q"]),
          Widget.new("Button",
            id: "b",
            label: "Backslash",
            action: "backslash",
            events: [on_press: "b"]
          ),
          Widget.new("Button",
            id: "g",
            label: "Backquote",
            action: "backquote",
            events: [on_press: "g"]
          )
        ])

      html = hotkey_html!(tree, keymap)
      assert html =~ ~s(aria-keyshortcuts="Control+&#39;")
      assert html =~ ~s(aria-hidden="true">Ctrl+&#39;</kbd>)

      doc = Floki.parse_fragment!(html)

      assert doc
             |> Floki.find("button")
             |> Enum.flat_map(&Floki.attribute(&1, "aria-keyshortcuts")) ==
               ["Control+'", "Control+\\", "Control+`"]

      assert doc |> Floki.find("kbd") |> Enum.map(&Floki.text/1) == [
               "Ctrl+'",
               "Ctrl+\\",
               "Ctrl+`"
             ]

      assert_snapshot(html, "button_hotkey_escaping")
    end

    test "the accessible name is exactly the label (4.1.2, 2.5.3)" do
      html = hotkey_html!(save_button(), save_keymap())
      doc = Floki.parse_fragment!(html)

      assert accessible_text(html) == ["Save"]
      assert [{"button", attrs, _}] = doc
      refute List.keymember?(attrs, "role", 0)
      refute List.keymember?(attrs, "aria-label", 0)
      assert {"type", "button"} in attrs
      assert [{"kbd", kbd_attrs, _}] = Floki.find(doc, "kbd")
      assert {"aria-hidden", "true"} in kbd_attrs
    end

    test "aria-keyshortcuts equals Hotkey.to_aria/1 and the hint equals to_string(:web) for every hotkey" do
      checked =
        for mods <- every_modifier_subset(), key <- Hotkey.keys(), reduce: 0 do
          count ->
            hotkey = %Hotkey{modifiers: Enum.filter(Hotkey.modifiers(), &(&1 in mods)), key: key}

            case Action.new(id: :act, label: "Act", hotkeys: %{web: hotkey}) do
              {:ok, action} ->
                {:ok, keymap} = Keymap.new([action])
                tree = save_button(action: "act")
                html = hotkey_html!(tree, keymap)

                expected_aria = Hotkey.to_aria(hotkey)
                expected_text = Hotkey.to_string(hotkey, :web)
                description = Keymap.describe(keymap, :act, :web)
                assert description.aria_keyshortcuts == expected_aria
                assert description.hotkey_text == expected_text

                escaped_aria =
                  expected_aria |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()

                escaped_text =
                  expected_text |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()

                assert html =~ ~s(aria-keyshortcuts="#{escaped_aria}"), inspect(hotkey)
                assert html =~ ~s(aria-hidden="true">#{escaped_text}</kbd>), inspect(hotkey)

                doc = Floki.parse_fragment!(html)
                assert Floki.attribute(doc, "button", "aria-keyshortcuts") == [expected_aria]
                assert doc |> Floki.find("kbd") |> Floki.text() == expected_text
                assert accessible_text(html) == ["Save"]
                count + 1

              # Reserved hotkeys (Tab, Shift+Tab, Enter, Space) cannot be declared.
              {:error, _} ->
                count
            end
        end

      assert checked == 16 * length(Hotkey.keys()) - 4
    end

    test "an action that the keymap does not have, or without a keymap, is :unknown_action" do
      tree = Widget.new("Column", [], [save_button(action: "nope")])

      assert {:error, [%{reason: :unknown_action, path: [0], field: :props, prop: :action} = e]} =
               HTMLRenderer.render(tree, keymap: save_keymap())

      assert e.message =~ ~s("nope")
      assert e.message =~ ~s("save")

      for opts <- [[], [keymap: nil]] do
        assert {:error, [%{reason: :unknown_action, path: [0]} = e]} =
                 HTMLRenderer.render(Widget.new("Column", [], [save_button()]), opts)

        assert e.message =~ "no keymap"
      end

      assert {:error, [%{reason: :unknown_action}]} = HTMLRenderer.render_to_string(save_button())
    end

    test "an action never creates an atom" do
      name = "lvn_never_an_atom_#{System.unique_integer([:positive])}"
      {:error, _} = HTMLRenderer.render(save_button(action: name), keymap: save_keymap())
      assert_raise ArgumentError, fn -> String.to_existing_atom(name) end
    end

    test "an action without a bound on_press is :action_without_on_press" do
      tree =
        Widget.new("Column", [], [Widget.new("Button", id: "s", label: "Save", action: "save")])

      assert {:error, [%{reason: :action_without_on_press, path: [0], prop: :action} = e]} =
               HTMLRenderer.render(tree, keymap: save_keymap())

      assert e.message =~ "on_press"
    end

    test "two widgets naming the same action give :duplicate_action on the later one" do
      tree =
        Widget.new("Column", [], [
          save_button(),
          Widget.new("Row", [], [save_button(id: "save2")])
        ])

      assert {:error, [%{reason: :duplicate_action, path: [1, 0], first_path: [0]} = e]} =
               HTMLRenderer.render(tree, keymap: save_keymap())

      assert e.message =~ "[0]"
      assert e.message =~ "[1, 0]"
    end

    test "errors come in pre-order and one node can report several" do
      tree =
        Widget.new("Column", [], [
          Widget.new("Button", label: " ", action: "nope", events: [on_press: "x"]),
          Widget.new("Button", label: "B", action: "nope")
        ])

      assert {:error, errors} = HTMLRenderer.render(tree, keymap: save_keymap())

      assert Enum.map(errors, &{&1.path, &1.reason}) == [
               {[0], :blank_label},
               {[0], :unknown_action},
               {[0], :missing_id},
               {[1], :unknown_action},
               {[1], :action_without_on_press},
               {[1], :duplicate_action}
             ]
    end

    test "only :keymap is accepted as an option" do
      tree = Widget.new("Column")

      assert_raise ArgumentError, ~r/takes no options/, fn ->
        HTMLRenderer.render(tree, foo: 1)
      end

      assert_raise ArgumentError, fn -> HTMLRenderer.render(tree, keymap: :x) end
      assert_raise ArgumentError, fn -> HTMLRenderer.render(tree, keymap: nil, keymap: nil) end

      assert_raise ArgumentError, fn ->
        HTMLRenderer.render(tree, keymap: save_keymap(), foo: 1)
      end
    end

    test "render(tree, keymap: nil) and with a keymap equal render(tree, []) for trees without action" do
      trees = [counter_tree() | WidgetTreeGen.core_trees(61, 50)]

      for tree <- trees do
        assert HTMLRenderer.render(tree, keymap: nil) == HTMLRenderer.render(tree, [])

        {:ok, with_keymap} = HTMLRenderer.render(tree, keymap: save_keymap())
        assert HTMLRenderer.html(with_keymap) == html!(tree)
      end
    end

    test "existing snapshots are unchanged with keymap: nil" do
      for {name, html} <- Snapshot.all(), not String.starts_with?(name, "button_hotkey") do
        refute html =~ "aria-keyshortcuts", name
        refute html =~ "lvn-hotkey", name
      end

      assert hotkey_html!(counter_tree(), nil) ==
               File.read!(Snapshot.path("counter")) |> String.trim_trailing("\n")
    end

    test "apply_ops/2 renders with the state's keymap (contract (a))" do
      keymap = save_keymap()
      old = Widget.new("Column", [], [Widget.new("Text", [id: "t"], ["a"])])

      new =
        Widget.new("Column", [], [
          Widget.new("Text", [id: "t"], ["b"]),
          save_button()
        ])

      {:ok, state} = HTMLRenderer.render(old, keymap: keymap)
      assert state.keymap == keymap
      {:ok, patched} = HTMLRenderer.apply_ops(state, Diff.diff(old, new))
      {:ok, expected} = HTMLRenderer.render(new, keymap: keymap)

      assert HTMLRenderer.html(patched) == HTMLRenderer.html(expected)
      assert HTMLRenderer.html(patched) =~ ~s(aria-keyshortcuts="Control+S")

      {:ok, remapped} = Keymap.remap(keymap, :save, :web, "Ctrl+Shift+S")
      {:ok, state} = HTMLRenderer.render(new, keymap: remapped)
      {:ok, back} = HTMLRenderer.apply_ops(state, Diff.diff(new, old))
      assert HTMLRenderer.html(back) == html!(old)
    end

    test "apply_ops/2 without a keymap reports an action as an invalid tree" do
      old = Widget.new("Column")
      new = Widget.new("Column", [], [save_button()])
      {:ok, state} = HTMLRenderer.render(old, [])

      assert {:error, %{reason: :invalid_tree, errors: [%{reason: :unknown_action}]}} =
               HTMLRenderer.apply_ops(state, Diff.diff(old, new))
    end

    test "hotkey output adds no tabindex, accesskey, role or other aria attribute (2.4.3)" do
      tree =
        Widget.new("Column", [], [
          Widget.new("Text", [], ["Doc"]),
          save_button(),
          Widget.new("Button", id: "x", label: "X", events: [on_press: "x"])
        ])

      html = hotkey_html!(tree, save_keymap())
      names = attribute_names(html)

      for name <- ~w(tabindex accesskey role aria-label onkeydown phx-keydown phx-window-keydown) do
        refute name in names, name
      end

      assert names |> Enum.filter(&String.starts_with?(&1, "aria-")) |> Enum.sort() ==
               ["aria-hidden", "aria-keyshortcuts"]

      ids =
        html
        |> Floki.parse_fragment!()
        |> Floki.find("button")
        |> Enum.flat_map(&Floki.attribute(&1, "id"))

      assert ids == ["save", "x"]
    end

    # R-064 (docs/adr/R-064.md, D7): the platform: option.
    defp mod_keymap, do: keymap!([[id: :save, label: "Save", hotkeys: %{default: "Mod+S"}]])

    defp platform_html!(tree, keymap, platform) do
      {:ok, state} = HTMLRenderer.render(tree, keymap: keymap, platform: platform)
      HTMLRenderer.html(state)
    end

    @tag :hotkey_snapshot
    test "platform: :macos shows ⌘S and exposes Meta+S for a Mod+S hotkey (snapshot, R-064)" do
      html = platform_html!(save_button(), mod_keymap(), :macos)

      assert html ==
               ~s(<button id="save" class="lvn-button lvn-button--filled" type="button" ) <>
                 ~s(aria-keyshortcuts="Meta+S" phx-click="save" phx-value-lvn_widget="save" ) <>
                 ~s(phx-value-lvn_event="on_press">Save<kbd class="lvn-hotkey" ) <>
                 ~s(aria-hidden="true">⌘S</kbd></button>)

      assert_snapshot(html, "button_hotkey_macos")

      # The accessible name is still the label only (4.1.2, 2.5.3).
      assert accessible_text(html) == ["Save"]

      for platform <- [:linux, :windows] do
        html = platform_html!(save_button(), mod_keymap(), platform)
        assert html =~ ~s(aria-keyshortcuts="Control+S")
        assert html =~ ~s(aria-hidden="true">Ctrl+S</kbd>)
      end
    end

    test "without platform:, or with :web, the output is byte for byte the R-061 output" do
      trees = [counter_tree(), save_button() | WidgetTreeGen.core_trees(64, 20)]

      for tree <- trees, keymap <- [nil, save_keymap()], keymap != nil or tree != save_button() do
        {:ok, plain} = HTMLRenderer.render(tree, keymap: keymap)
        {:ok, web} = HTMLRenderer.render(tree, keymap: keymap, platform: :web)
        assert HTMLRenderer.html(web) == HTMLRenderer.html(plain)
      end

      assert hotkey_html!(save_button(), save_keymap()) ==
               File.read!(Snapshot.path("button_hotkey")) |> String.trim_trailing("\n")

      # A Mod hotkey resolves to Ctrl on :web, as the ticket's out-of-scope note says.
      assert hotkey_html!(save_button(), mod_keymap()) ==
               File.read!(Snapshot.path("button_hotkey")) |> String.trim_trailing("\n")
    end

    test "apply_ops/2 and render_list_item/3 keep the platform" do
      old = Widget.new("Column", [], [Widget.new("Text", [id: "t"], ["a"])])
      new = Widget.new("Column", [], [Widget.new("Text", [id: "t"], ["b"]), save_button()])

      {:ok, state} = HTMLRenderer.render(old, keymap: mod_keymap(), platform: :macos)
      assert state.platform == :macos
      {:ok, patched} = HTMLRenderer.apply_ops(state, Diff.diff(old, new))
      assert HTMLRenderer.html(patched) =~ ~s(aria-keyshortcuts="Meta+S")
      assert HTMLRenderer.html(patched) =~ "⌘S"

      list = Widget.new("ListView", id: "notes", label: "Notes", stream: "notes")
      item = Widget.new("Text", [id: "notes-1"], ["Milk"])

      assert HTMLRenderer.render_list_item(list, item, keymap: mod_keymap(), platform: :macos) ==
               HTMLRenderer.render_list_item(list, item, keymap: mod_keymap())
    end

    test "a hotkey reserved on the platform is not rendered there" do
      keymap = keymap!([[id: :save, label: "Save", hotkeys: %{default: "Ctrl+Option+S"}]])

      refute platform_html!(save_button(), keymap, :macos) =~ "aria-keyshortcuts"
      refute platform_html!(save_button(), keymap, :macos) =~ "<kbd"

      assert platform_html!(save_button(), keymap, :linux) =~
               ~s(aria-keyshortcuts="Control+Alt+S")
    end

    test "a bad platform: raises ArgumentError naming the option" do
      for bad <- [:tv, "macos", nil] do
        opts = [keymap: save_keymap(), platform: bad]

        if bad == nil do
          # nil is the default, like keymap: nil.
          assert {:ok, _} = HTMLRenderer.render(save_button(), opts)
        else
          assert_raise ArgumentError, ~r/:platform/, fn ->
            HTMLRenderer.render(save_button(), opts)
          end
        end
      end

      assert_raise ArgumentError, ~r/takes no options/, fn ->
        HTMLRenderer.render(save_button(),
          keymap: save_keymap(),
          platform: :macos,
          platform: :linux
        )
      end
    end

    test "the macOS hint with ⌘ and ⌥ inherits the label colour, which has at least 4.5:1 (1.4.3)" do
      keymap =
        keymap!([
          [id: :save, label: "Save", hotkeys: %{default: "Mod+S"}],
          [id: :find, label: "Find", hotkeys: %{default: "Mod+Alt+F"}]
        ])

      tree =
        Widget.new("Row", [], [
          save_button(),
          Widget.new("Button",
            id: "find",
            label: "Find",
            variant: :outlined,
            action: "find",
            events: [on_press: "find"]
          )
        ])

      html = platform_html!(tree, keymap, :macos)
      kbds = html |> Floki.parse_fragment!() |> Floki.find("kbd")
      assert Enum.map(kbds, &Floki.text/1) == ["⌘S", "⌥⌘F"]

      # No inline colour, so the .lvn-hotkey rule (color: inherit, tested
      # above) gives the hint the label's colour pair.
      for kbd <- kbds do
        assert Floki.attribute(kbd, "class") == ["lvn-hotkey"]
        assert Floki.attribute(kbd, "style") == []
      end

      css = File.read!(HTMLRenderer.stylesheet_path())
      assert rule(css, ".lvn-hotkey") =~ ~r/(^|[\s;])color:\s*inherit\s*;/
      c = Contrast.colors(css)
      assert Contrast.ratio(c["--lvn-color-on-primary"], c["--lvn-color-primary"]) >= 4.5
      assert Contrast.ratio(c["--lvn-color-primary"], c["--lvn-color-background"]) >= 4.5
      assert Contrast.ratio(c["--lvn-color-text"], c["--lvn-color-background"]) >= 4.5
    end
  end

  describe "hotkeys: stylesheet" do
    setup do
      %{css: File.read!(HTMLRenderer.stylesheet_path())}
    end

    test ".lvn-hotkey inherits color and size and has no opacity (1.4.3, 1.4.11, 1.4.1)",
         %{css: css} do
      body = rule(css, ".lvn-hotkey")

      assert body =~ ~r/(^|[\s;])color:\s*inherit\s*;/
      assert body =~ ~r/font-size:\s*inherit\s*;/
      refute body =~ ~r/opacity/

      for [value] <- Regex.scan(~r/(?:^|[\s;])color:\s*([^;]+);/, body, capture: :all_but_first) do
        assert String.trim(value) == "inherit"
      end

      for [value] <- Regex.scan(~r/font-size:\s*([^;]+);/, body, capture: :all_but_first) do
        value = String.trim(value)
        assert value == "inherit" or em_at_least_one?(value), value
      end

      refute body =~ ~r/background/
    end

    test ".lvn-hotkey uses only em or rem lengths and allows wrapping (1.4.4, 1.4.10)",
         %{css: css} do
      body = rule(css, ".lvn-hotkey")

      for [number, unit] <- Regex.scan(~r/(\d*\.?\d+)([a-z%]*)/, body, capture: :all_but_first),
          number != "0" do
        assert unit in ["em", "rem"], "#{number}#{unit}"
      end

      refute body =~ ~r/white-space/
      refute body =~ ~r/nowrap/
      assert body =~ ~r/margin-inline-start:\s*0\.5em/
    end

    test ".lvn-hotkey sets no outline and the focus rule is unchanged (2.4.7)", %{css: css} do
      refute rule(css, ".lvn-hotkey") =~ ~r/outline/

      assert rule(css, ".lvn-button:focus-visible") ==
               "\n  outline: 2px solid var(--lvn-color-focus);\n  outline-offset: 2px;\n"
    end

    defp em_at_least_one?(value) do
      case Regex.run(~r/^(\d*\.?\d+)r?em$/, value, capture: :all_but_first) do
        [n] -> elem(Float.parse(n), 0) >= 1.0
        nil -> false
      end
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

      # The only rule allowed to remove an outline is the screen container's
      # (docs/adr/R-063.md): it is focused by script and is not a control.
      # Every other rule, and so every control, keeps its outline.
      assert rule(css, ".lvn-screen:focus") =~ ~r/^\s*outline:\s*none;\s*$/
      without_container = String.replace(css, ~r/\n\.lvn-screen:focus\s*\{[^}]*\}/, "")
      refute without_container =~ ~r/outline:\s*(none|0)\b/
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
                 --lvn-color-on-primary --lvn-color-border --lvn-color-focus
                 --lvn-color-surface --lvn-color-error))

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

  describe "screen transitions (R-016)" do
    alias LiveViewNative.UI.Transition.{
      FadeTransition,
      NoTransition,
      SlideTransition,
      SwapTransition
    }

    test "transition_classes/1 returns the class contract for all seven cases" do
      cases = [
        {NoTransition.new(), []},
        {FadeTransition.new(), ["lvn-transition", "lvn-transition--fade"]},
        {SlideTransition.new(direction: :left), ["lvn-transition", "lvn-transition--slide-left"]},
        {SlideTransition.new(direction: :right),
         ["lvn-transition", "lvn-transition--slide-right"]},
        {SlideTransition.new(direction: :up), ["lvn-transition", "lvn-transition--slide-up"]},
        {SlideTransition.new(direction: :down), ["lvn-transition", "lvn-transition--slide-down"]},
        {SwapTransition.new(), ["lvn-transition", "lvn-transition--swap"]}
      ]

      for {transition, classes} <- cases do
        assert HTMLRenderer.transition_classes(transition) == classes, inspect(transition)
      end
    end

    test "transition_classes/1 returns [] for a duration of 0, which must not animate" do
      for module <- [FadeTransition, SlideTransition, SwapTransition] do
        assert HTMLRenderer.transition_classes(module.new(duration: 0)) == []
      end
    end

    test "transition_style/1 sets the duration custom property, or nil" do
      assert HTMLRenderer.transition_style(FadeTransition.new(duration: 250)) ==
               "--lvn-transition-duration:250ms"

      assert HTMLRenderer.transition_style(SlideTransition.new()) ==
               "--lvn-transition-duration:400ms"

      assert HTMLRenderer.transition_style(SwapTransition.new(duration: 5000)) ==
               "--lvn-transition-duration:5000ms"

      assert HTMLRenderer.transition_style(NoTransition.new()) == nil
      assert HTMLRenderer.transition_style(FadeTransition.new(duration: 0)) == nil
    end

    test "both raise for a value that is not a valid transition" do
      for bad <- [:fade, nil, %SlideTransition{direction: :diagonal}] do
        assert_raise ArgumentError, ~r/transition_classes\/1 expects/, fn ->
          HTMLRenderer.transition_classes(bad)
        end

        assert_raise ArgumentError, ~r/transition_style\/1 expects/, fn ->
          HTMLRenderer.transition_style(bad)
        end
      end
    end

    test "the moduledoc documents the transition class contract" do
      {:docs_v1, _, _, _, %{"en" => moduledoc}, _, _} = Code.fetch_docs(HTMLRenderer)

      for name <-
            ~w(lvn-transition lvn-transition--fade lvn-transition--slide-left lvn-transition--swap --lvn-transition-duration) do
        assert moduledoc =~ name
      end

      refute moduledoc =~ "R-016 and Phase 3"
    end
  end

  describe "box layout (R-020)" do
    @single_child ~w(Container Padding Center Align SizedBox Expanded Flexible)
    @box_types ~w(Container Padding Center Align SizedBox Spacer Expanded Flexible)

    defp text(s), do: Widget.new("Text", [], [s])
    defp row(children), do: Widget.new("Row", [], children)

    defp ok_html!(tree) do
      assert {:ok, html} = HTMLRenderer.render_to_string(tree)
      html
    end

    defp errors!(tree) do
      assert {:error, errors} = HTMLRenderer.render(tree, [])
      errors
    end

    # A tree that uses all eight widgets, with a Text and a Button inside.
    defp all_boxes_tree do
      Widget.new("Column", [], [
        Widget.new("Container", [padding: 16, color: :surface, border: 1, radius: 4], [
          Widget.new("Padding", [padding_x: 8], [
            Widget.new("Center", [], [text("Title")])
          ])
        ]),
        Widget.new("Row", [], [
          Widget.new("Expanded", [], [
            Widget.new("Align", [alignment: :center_start], [
              Widget.new("Button", id: "save", label: "Save", events: [on_press: "save"])
            ])
          ]),
          Widget.new("Spacer", []),
          Widget.new("Flexible", [fit: :tight], [Widget.new("SizedBox", width: 24, height: 8)])
        ])
      ])
    end

    test "Container with every size and a color renders the exact string" do
      tree =
        Widget.new(
          "Container",
          [
            padding: 16,
            margin_x: 8,
            width: 320,
            height: 48,
            border: 1,
            radius: 4,
            color: :primary
          ],
          [text("Hi")]
        )

      assert ok_html!(tree) ==
               ~s(<div class="lvn-container lvn-container--primary" style="--lvn-padding:1rem;) <>
                 ~s(--lvn-margin-x:0.5rem;--lvn-width:20rem;--lvn-height:3rem;) <>
                 ~s(--lvn-border:0.0625rem;--lvn-radius:0.25rem">) <>
                 ~s(<span class="lvn-text">Hi</span></div>)
    end

    test "Container writes all ten custom properties in declaration order" do
      props = [
        radius: 10,
        border: 9,
        height: 8,
        width: 7,
        margin_y: 6,
        margin_x: 5,
        margin: 4,
        padding_y: 3,
        padding_x: 2,
        padding: 1
      ]

      [style] =
        Widget.new("Container", props)
        |> ok_html!()
        |> Floki.parse_fragment!()
        |> Floki.attribute("style")

      names = style |> String.split(";") |> Enum.map(&(&1 |> String.split(":") |> hd()))

      assert names ==
               ~w(--lvn-padding --lvn-padding-x --lvn-padding-y --lvn-margin --lvn-margin-x
                  --lvn-margin-y --lvn-width --lvn-height --lvn-border --lvn-radius)
    end

    test "Container with no props has no style" do
      assert ok_html!(Widget.new("Container", [])) == ~s(<div class="lvn-container"></div>)
    end

    test "each color adds its modifier class" do
      for color <- [:background, :surface, :primary] do
        assert ok_html!(Widget.new("Container", color: color)) ==
                 ~s(<div class="lvn-container lvn-container--#{color}"></div>)
      end
    end

    test "a size of 0 is valid and written as 0rem" do
      assert ok_html!(Widget.new("Container", padding: 0)) ==
               ~s(<div class="lvn-container" style="--lvn-padding:0rem"></div>)
    end

    test "Padding renders with and without props" do
      assert ok_html!(Widget.new("Padding", [])) == ~s(<div class="lvn-padding"></div>)

      assert ok_html!(
               Widget.new("Padding", [padding: 16, padding_x: 8, padding_y: 4], [text("x")])
             ) ==
               ~s(<div class="lvn-padding" style="--lvn-padding:1rem;--lvn-padding-x:0.5rem;) <>
                 ~s(--lvn-padding-y:0.25rem"><span class="lvn-text">x</span></div>)
    end

    test "Center renders empty and with a child" do
      assert ok_html!(Widget.new("Center", [])) ==
               ~s(<div class="lvn-align lvn-align--center"></div>)

      assert ok_html!(Widget.new("Center", [], [text("x")])) ==
               ~s(<div class="lvn-align lvn-align--center"><span class="lvn-text">x</span></div>)
    end

    test "SizedBox renders with and without props" do
      assert ok_html!(Widget.new("SizedBox", [])) == ~s(<div class="lvn-sized-box"></div>)

      assert ok_html!(Widget.new("SizedBox", width: 24, height: 8)) ==
               ~s(<div class="lvn-sized-box" style="--lvn-width:1.5rem;--lvn-height:0.5rem"></div>)

      assert ok_html!(Widget.new("SizedBox", height: 8)) ==
               ~s(<div class="lvn-sized-box" style="--lvn-height:0.5rem"></div>)
    end

    test "Expanded renders with the default and a set flex" do
      assert ok_html!(row([Widget.new("Expanded", [])])) ==
               ~s(<div class="lvn-row"><div class="lvn-expanded" style="--lvn-flex:1"></div></div>)

      assert ok_html!(row([Widget.new("Expanded", [flex: 3], [text("x")])])) ==
               ~s(<div class="lvn-row"><div class="lvn-expanded" style="--lvn-flex:3">) <>
                 ~s(<span class="lvn-text">x</span></div></div>)
    end

    test "Flexible renders both fits with the default and a set flex" do
      assert ok_html!(row([Widget.new("Flexible", [])])) ==
               ~s(<div class="lvn-row"><div class="lvn-flexible lvn-flexible--loose" ) <>
                 ~s(style="--lvn-flex:1"></div></div>)

      assert ok_html!(row([Widget.new("Flexible", [flex: 2, fit: :tight], [text("x")])])) ==
               ~s(<div class="lvn-row"><div class="lvn-flexible lvn-flexible--tight" ) <>
                 ~s(style="--lvn-flex:2"><span class="lvn-text">x</span></div></div>)
    end

    test "Align renders the class for all nine alignments" do
      expected = %{
        top_start: "top-start",
        top_center: "top-center",
        top_end: "top-end",
        center_start: "center-start",
        center: "center",
        center_end: "center-end",
        bottom_start: "bottom-start",
        bottom_center: "bottom-center",
        bottom_end: "bottom-end"
      }

      for {alignment, class} <- expected do
        assert ok_html!(Widget.new("Align", alignment: alignment)) ==
                 ~s(<div class="lvn-align lvn-align--#{class}"></div>)
      end

      assert ok_html!(Widget.new("Align", [])) == ok_html!(Widget.new("Center", []))

      assert ok_html!(Widget.new("Align", alignment: :center)) ==
               ok_html!(Widget.new("Center", []))
    end

    test "Spacer in a Row is aria-hidden with its flex" do
      assert ok_html!(row([Widget.new("Spacer", [])])) ==
               ~s(<div class="lvn-row"><div class="lvn-spacer" aria-hidden="true" ) <>
                 ~s(style="--lvn-flex:1"></div></div>)

      assert ok_html!(row([Widget.new("Spacer", flex: 2)])) =~
               ~s(<div class="lvn-spacer" aria-hidden="true" style="--lvn-flex:2"></div>)
    end

    test "a keyed box widget gets its id attribute first" do
      assert ok_html!(Widget.new("Container", id: "card", padding: 8)) ==
               ~s(<div id="card" class="lvn-container" style="--lvn-padding:0.5rem"></div>)

      assert ok_html!(row([Widget.new("Spacer", id: "gap")])) =~
               ~s(<div id="gap" class="lvn-spacer" aria-hidden="true" style="--lvn-flex:1">)

      for type <- @single_child -- ["Expanded", "Flexible", "Container"] do
        assert ok_html!(Widget.new(type, id: "k")) =~ ~r/^<div id="k" class="/
      end
    end

    test "the round trip holds when padding changes and a child moves between two Expanded" do
      old =
        Widget.new("Container", [id: "card", padding: 8], [
          row([
            Widget.new("Expanded", [id: "left"], [Widget.new("Button", id: "a", label: "A")]),
            Widget.new("Expanded", [id: "right"], [])
          ])
        ])

      new =
        Widget.new("Container", [id: "card", padding: 24], [
          row([
            Widget.new("Expanded", [id: "left"], []),
            Widget.new("Expanded", [id: "right"], [Widget.new("Button", id: "a", label: "A")])
          ])
        ])

      ops = Diff.diff(old, new)
      assert ops != []
      assert {:ok, patched} = HTMLRenderer.apply_ops(render!(old), ops)
      assert HTMLRenderer.html(patched) == html!(new)
      assert HTMLRenderer.html(patched) =~ ~s(--lvn-padding:1.5rem)
      assert HTMLRenderer.html(patched) =~ ~s(<div id="card" class="lvn-container")
    end

    test "text children and attribute values are escaped" do
      assert ok_html!(Widget.new("Container", [id: "a\"<b"], [text("1 < 2 & \"x\"")])) ==
               ~s(<div id="a&quot;&lt;b" class="lvn-container">) <>
                 ~s(<span class="lvn-text">1 &lt; 2 &amp; &quot;x&quot;</span></div>)

      assert ok_html!(Widget.new("Container", [], ["<b>raw</b>"])) ==
               ~s(<div class="lvn-container">&lt;b&gt;raw&lt;/b&gt;</div>)
    end

    test "sizes are rem, never px (1.4.4)" do
      html = html!(all_boxes_tree())
      refute html =~ "px"

      for node <- html |> Floki.parse_fragment!() |> Floki.find("div[style]"),
          style <- Floki.attribute(node, "style"),
          declaration <- String.split(style, ";") do
        assert declaration =~ ~r/^--lvn-(flex:\d+|[a-z-]+:\d+(\.\d+)?rem)$/, declaration
      end
    end

    # Errors

    test "each single-child widget with two children is :too_many_children" do
      for type <- @single_child do
        box = Widget.new(type, [], [text("a"), "b"])
        tree = row([box])

        assert [%{path: [0], field: :children, reason: :too_many_children} = error] =
                 errors!(tree),
               type

        assert error.message =~ "a #{type} holds at most one child"
        assert error.message =~ "Column or a Row"
      end
    end

    test "one child, text or widget, is fine for every single-child widget" do
      for type <- @single_child, child <- [text("a"), "b"] do
        assert {:ok, _} = HTMLRenderer.render(row([Widget.new(type, [], [child])]), []), type
      end
    end

    test "Spacer with a child is :children_not_allowed" do
      for child <- ["x", text("x")] do
        assert [%{path: [0], field: :children, reason: :children_not_allowed} = error] =
                 errors!(row([Widget.new("Spacer", [], [child])]))

        assert error.message =~ "Spacer"
        assert error.message =~ "hidden from screen readers"
      end
    end

    test "Spacer, Expanded and Flexible must sit directly in a Column or a Row" do
      for type <- ~w(Spacer Expanded Flexible) do
        assert [%{path: [], field: :type, reason: :not_in_flex_parent} = root_error] =
                 errors!(Widget.new(type, []))

        assert root_error.message =~ "the root"

        assert [%{path: [0], field: :type, reason: :not_in_flex_parent} = error] =
                 errors!(Widget.new("Container", [], [Widget.new(type, [])]))

        assert error.message =~ "inside a Container"
        assert error.message =~ "directly in a Column or a Row"

        for parent <- ~w(Row Column) do
          assert {:ok, _} =
                   HTMLRenderer.render(Widget.new(parent, [], [Widget.new(type, [])]), [])
        end
      end
    end

    test "negative sizes and flex below 1 are :out_of_range with the prop" do
      cases = [
        {Widget.new("Container", padding: -1), :padding, "0"},
        {Widget.new("SizedBox", width: -0.5), :width, "0"},
        {Widget.new("Container", radius: -2), :radius, "0"},
        {Widget.new("Padding", padding_y: -3), :padding_y, "0"},
        {Widget.new("Container", margin: -4), :margin, "0"},
        {row([Widget.new("Spacer", flex: 0)]), :flex, "1"},
        {row([Widget.new("Expanded", flex: -1)]), :flex, "1"},
        {row([Widget.new("Flexible", flex: 0)]), :flex, "1"}
      ]

      for {tree, prop, min} <- cases do
        assert [%{field: :props, reason: :out_of_range, prop: ^prop} = error] = errors!(tree)
        assert error.message =~ "#{inspect(prop)} must be #{min} or more"
      end
    end

    test ":out_of_range errors come in prop declaration order" do
      tree = Widget.new("Container", radius: -1, padding: -1, width: -1)

      assert Enum.map(errors!(tree), & &1.prop) == [:padding, :width, :radius]
    end

    test "errors come in pre-order, per node range then children then parent" do
      tree =
        Widget.new("Container", [], [
          Widget.new("Expanded", [flex: 0], [text("a"), text("b")])
        ])

      assert Enum.map(errors!(tree), & &1.reason) ==
               [:out_of_range, :too_many_children, :not_in_flex_parent]
    end

    test "an unknown prop gets a did-you-mean hint; an unknown color is :invalid_prop_value" do
      assert {:error, [error]} =
               HTMLRenderer.render(Widget.new("Container", colour: :primary), [])

      assert %{reason: :unknown_prop} = error
      assert error.message =~ ":color"

      assert {:error, [%{reason: :invalid_prop_value, prop: :color}]} =
               HTMLRenderer.render(Widget.new("Container", color: :red), [])
    end

    test "apply_ops returns :invalid_tree for a broken layout and keeps the old HTML" do
      state = render!(Widget.new("Column", [], [Widget.new("Container", [], [text("a")])]))
      before = HTMLRenderer.html(state)

      for {ops, reason} <- [
            {[{:insert, [0, 1], "b"}], :too_many_children},
            {[{:update, [0], %{props: %{set: %{padding: -1}, unset: []}}}], :out_of_range},
            {[{:remove, [0, 0]}, {:insert, [0, 0], Widget.new("Spacer", [])}],
             :not_in_flex_parent}
          ] do
        assert {:error, %{reason: :invalid_tree, errors: [%{reason: ^reason}]}} =
                 HTMLRenderer.apply_ops(state, ops)

        assert HTMLRenderer.html(state) == before
      end

      spacer_state = render!(row([Widget.new("Spacer", [])]))

      assert {:error, %{reason: :invalid_tree, errors: [%{reason: :children_not_allowed}]}} =
               HTMLRenderer.apply_ops(spacer_state, [{:insert, [0, 0], "x"}])
    end

    # Accessibility

    test "no box widget emits role, tabindex, aria-label or aria-* other than Spacer's (4.1.2)" do
      html = html!(all_boxes_tree())

      refute html =~ "role="
      refute html =~ "tabindex"
      refute html =~ "aria-label"

      aria = Regex.scan(~r/\saria-[a-z]+="[^"]*"/, html) |> List.flatten()
      assert aria == [~s( aria-hidden="true")]

      assert [_spacer] =
               html |> Floki.parse_fragment!() |> Floki.find(".lvn-spacer[aria-hidden=true]")
    end

    test "a Button inside Container > Padding > Center keeps its native element, name and state" do
      for disabled <- [false, true] do
        button = Widget.new("Button", id: "b", label: "Send", disabled: disabled)

        tree =
          Widget.new("Container", [padding: 8], [
            Widget.new("Padding", [padding: 4], [Widget.new("Center", [], [button])])
          ])

        bare = html!(button)
        assert bare =~ ~s(<button id="b" class="lvn-button lvn-button--filled" type="button")
        assert String.contains?(html!(tree), bare)

        [element] = tree |> html!() |> Floki.parse_fragment!() |> Floki.find("button")
        assert Floki.text(element) == "Send"
        has_disabled = Floki.attribute(element, "disabled") != []
        assert has_disabled == disabled
      end
    end

    test "assert_accessible passes and only the Spacer is hidden in the accessibility tree" do
      {:ok, state} = TestRenderer.render(all_boxes_tree(), defs: Widgets.core())
      assert LiveViewNative.UI.Test.assert_accessible(state) == state

      info = TestRenderer.accessibility(state)
      assert [%{type: "Spacer", role: nil}] = Enum.filter(info, & &1.hidden)

      exposed = Enum.reject(info, & &1.hidden)
      assert %{role: :text, name: "Title"} = Enum.find(exposed, &(&1.type == "Text"))

      assert %{role: :button, name: "Save", state: %{disabled: false}} =
               Enum.find(exposed, &(&1.type == "Button"))

      for entry <- exposed, entry.type in @box_types do
        assert %{role: :generic, name: nil} = entry
      end

      assert Enum.sort(Enum.uniq(Enum.map(info, & &1.type))) ==
               Enum.sort(["Column", "Row", "Text", "Button" | @box_types])
    end

    test "tab order of buttons inside Align, Expanded and Container is the tree order (2.4.3)" do
      for alignment <- [
            :top_start,
            :top_center,
            :top_end,
            :center_start,
            :center,
            :center_end,
            :bottom_start,
            :bottom_center,
            :bottom_end
          ] do
        tree =
          Widget.new("Column", [], [
            Widget.new("Align", [alignment: alignment], [
              Widget.new("Button", id: "one", label: "1")
            ]),
            row([
              Widget.new("Expanded", [], [Widget.new("Button", id: "two", label: "2")])
            ]),
            Widget.new("Container", [color: :primary], [
              Widget.new("Button", id: "three", label: "3")
            ])
          ])

        ids =
          tree
          |> html!()
          |> Floki.parse_fragment!()
          |> Floki.find("button")
          |> Enum.flat_map(&Floki.attribute(&1, "id"))

        assert ids == ["one", "two", "three"]
      end
    end

    test "the moduledoc documents the box layout contract" do
      {:docs_v1, _, _, _, %{"en" => moduledoc}, _, _} = Code.fetch_docs(HTMLRenderer)

      for name <-
            ~w(lvn-container lvn-container--surface lvn-padding lvn-align--bottom-end
               lvn-sized-box lvn-spacer lvn-expanded lvn-flexible--tight --lvn-flex
               --lvn-padding-x aria-hidden :too_many_children :not_in_flex_parent :out_of_range) do
        assert moduledoc =~ name, name
      end

      refute moduledoc =~ "R-020 to R-034"
    end
  end

  describe "stack layouts (R-021)" do
    @stack_alignments %{
      top_start: "top-start",
      top_center: "top-center",
      top_end: "top-end",
      center_start: "center-start",
      center: "center",
      center_end: "center-end",
      bottom_start: "bottom-start",
      bottom_center: "bottom-center",
      bottom_end: "bottom-end"
    }

    defp stack(props \\ [], children), do: Widget.new("Stack", props, children)
    defp positioned(props \\ [], children), do: Widget.new("Positioned", props, children)
    defp wrap(props \\ [], children), do: Widget.new("Wrap", props, children)
    defp button(id), do: Widget.new("Button", id: id, label: String.upcase(id))

    # A tree with all three widgets and three buttons, one in each.
    defp all_stacks_tree do
      Widget.new("Column", [], [
        stack([alignment: :center], [
          text("Under"),
          button("one"),
          positioned([top: 4, end: 4], [button("two")])
        ]),
        wrap([spacing: 8, run_spacing: 4], [button("three"), text("tail")])
      ])
    end

    # `button_ids/1` is defined in the "identity" block above.

    # Exact HTML strings

    test "Stack with defaults renders top-start and its children in tree order" do
      assert ok_html!(stack([text("a"), text("b")])) ==
               ~s(<div class="lvn-stack lvn-stack--top-start">) <>
                 ~s(<span class="lvn-text">a</span><span class="lvn-text">b</span></div>)

      assert ok_html!(stack([alignment: :bottom_end], [])) ==
               ~s(<div class="lvn-stack lvn-stack--bottom-end"></div>)
    end

    test "Stack renders the class for all nine alignments" do
      for {alignment, class} <- @stack_alignments do
        assert ok_html!(stack([alignment: alignment], [])) ==
                 ~s(<div class="lvn-stack lvn-stack--#{class}"></div>)
      end
    end

    test "Positioned with top and end renders only those custom properties" do
      assert ok_html!(stack([positioned([top: 8, end: 16], [text("x")])])) ==
               ~s(<div class="lvn-stack lvn-stack--top-start">) <>
                 ~s(<div class="lvn-positioned" style="--lvn-top:0.5rem;--lvn-end:1rem">) <>
                 ~s(<span class="lvn-text">x</span></div></div>)
    end

    test "Positioned with no props has no style" do
      assert ok_html!(stack([positioned([])])) ==
               ~s(<div class="lvn-stack lvn-stack--top-start">) <>
                 ~s(<div class="lvn-positioned"></div></div>)
    end

    test "Positioned writes all six custom properties in declaration order" do
      props = [height: 6, width: 5, end: 4, start: 3, bottom: 2, top: 1]

      assert ok_html!(stack([positioned(props, [])])) ==
               ~s(<div class="lvn-stack lvn-stack--top-start"><div class="lvn-positioned" ) <>
                 ~s(style="--lvn-top:0.0625rem;--lvn-bottom:0.125rem;--lvn-start:0.1875rem;) <>
                 ~s(--lvn-end:0.25rem;--lvn-width:0.3125rem;--lvn-height:0.375rem"></div></div>)
    end

    test "Positioned offsets of 0 are valid and written as 0rem" do
      assert ok_html!(stack([positioned([top: 0, start: 0], [])])) =~
               ~s(<div class="lvn-positioned" style="--lvn-top:0rem;--lvn-start:0rem"></div>)
    end

    test "Wrap with defaults has all four classes and no style" do
      assert ok_html!(wrap([text("a")])) ==
               ~s(<div class="lvn-wrap lvn-wrap--horizontal lvn-wrap--align-start ) <>
                 ~s(lvn-wrap--cross-start"><span class="lvn-text">a</span></div>)
    end

    test "Wrap with direction, alignment and both spacings" do
      tree =
        wrap([direction: :vertical, alignment: :space_between, spacing: 8, run_spacing: 4], [])

      assert ok_html!(tree) ==
               ~s(<div class="lvn-wrap lvn-wrap--vertical lvn-wrap--align-space-between ) <>
                 ~s(lvn-wrap--cross-start" style="--lvn-spacing:0.5rem;--lvn-run-spacing:0.25rem">) <>
                 ~s(</div>)

      assert ok_html!(wrap([run_spacing: 4], [])) =~ ~s( style="--lvn-run-spacing:0.25rem")
    end

    test "Wrap renders one class per alignment and per cross alignment" do
      for {alignment, class} <- [
            start: "start",
            center: "center",
            end: "end",
            space_between: "space-between",
            space_around: "space-around",
            space_evenly: "space-evenly"
          ] do
        assert ok_html!(wrap([alignment: alignment], [])) ==
                 ~s(<div class="lvn-wrap lvn-wrap--horizontal lvn-wrap--align-#{class} ) <>
                   ~s(lvn-wrap--cross-start"></div>)
      end

      for cross <- [:start, :center, :end] do
        assert ok_html!(wrap([cross_alignment: cross], [])) ==
                 ~s(<div class="lvn-wrap lvn-wrap--horizontal lvn-wrap--align-start ) <>
                   ~s(lvn-wrap--cross-#{cross}"></div>)
      end
    end

    test "a keyed Stack, Positioned or Wrap gets its id attribute first" do
      assert ok_html!(stack([id: "s"], [])) =~ ~r/^<div id="s" class="lvn-stack /
      assert ok_html!(wrap([id: "w", spacing: 8], [])) =~ ~r/^<div id="w" class="lvn-wrap /

      assert ok_html!(stack([positioned([id: "p", top: 8], [])])) =~
               ~s(<div id="p" class="lvn-positioned" style="--lvn-top:0.5rem">)
    end

    test "the round trip holds when children of a Stack and of a Wrap are added, moved and removed" do
      old =
        Widget.new("Column", [], [
          stack([id: "s"], [
            Widget.new("Text", [id: "t1"], ["a"]),
            positioned([id: "p1", top: 4], [button("b1")]),
            positioned([id: "p2", end: 8], [])
          ]),
          wrap([id: "w", spacing: 8], [button("w1"), button("w2"), button("w3")])
        ])

      new =
        Widget.new("Column", [], [
          stack([id: "s", alignment: :center], [
            positioned([id: "p2", end: 16], []),
            Widget.new("Text", [id: "t1"], ["a"]),
            positioned([id: "p3", bottom: 0], [button("b3")])
          ]),
          wrap([id: "w", spacing: 4, run_spacing: 2], [button("w3"), button("w4"), button("w1")])
        ])

      ops = Diff.diff(old, new)
      assert ops != []
      assert {:ok, patched} = HTMLRenderer.apply_ops(render!(old), ops)
      assert HTMLRenderer.html(patched) == html!(new)
      assert button_ids(HTMLRenderer.html(patched)) == ["b3", "w3", "w4", "w1"]
    end

    test "sizes are rem, never px (1.4.4)" do
      html = html!(all_stacks_tree())
      refute html =~ "px"

      for node <- html |> Floki.parse_fragment!() |> Floki.find("div[style]"),
          style <- Floki.attribute(node, "style"),
          declaration <- String.split(style, ";") do
        assert declaration =~ ~r/^--lvn-[a-z-]+:\d+(\.\d+)?rem$/, declaration
      end
    end

    # Errors

    test "Positioned outside a Stack is :not_in_stack with field :type and its path" do
      assert [%{path: [], field: :type, reason: :not_in_stack} = root] =
               errors!(positioned([]))

      assert root.message =~ "the root"
      assert root.message =~ "place it directly in a Stack"

      for parent <- ["Column", "Wrap", "Container"] do
        tree = Widget.new("Column", [], [text("x"), Widget.new(parent, [], [positioned([])])])

        assert [%{path: [1, 0], field: :type, reason: :not_in_stack} = error] = errors!(tree),
               parent

        assert error.message =~ "inside a #{parent}"
      end

      assert {:ok, _} = HTMLRenderer.render(stack([positioned([top: 1], [text("x")])]), [])
    end

    test "a Positioned nested in a Positioned without a Stack between them is :not_in_stack" do
      tree = stack([positioned([positioned([])])])
      assert [%{path: [0, 0], reason: :not_in_stack}] = errors!(tree)
    end

    test "Positioned with two children is :too_many_children" do
      assert [%{path: [0], field: :children, reason: :too_many_children} = error] =
               errors!(stack([positioned([text("a"), "b"])]))

      assert error.message =~ "a Positioned holds at most one child"
    end

    test "negative Positioned offsets and sizes are :out_of_range, in declaration order" do
      for prop <- ~w(top bottom start end width height)a do
        assert [%{path: [0], field: :props, reason: :out_of_range, prop: ^prop} = error] =
                 errors!(stack([positioned([{prop, -1}], [])]))

        assert error.message =~ "#{inspect(prop)} must be 0 or more"
      end

      tree = stack([positioned([width: -2, top: -1], [])])
      assert Enum.map(errors!(tree), & &1.prop) == [:top, :width]
    end

    test "negative Wrap spacing and run_spacing are :out_of_range, in declaration order" do
      assert [%{prop: :spacing, reason: :out_of_range}] = errors!(wrap([spacing: -1], []))

      assert [%{prop: :run_spacing, reason: :out_of_range}] =
               errors!(wrap([run_spacing: -0.5], []))

      assert Enum.map(errors!(wrap([run_spacing: -1, spacing: -1], [])), & &1.prop) ==
               [:spacing, :run_spacing]
    end

    test "per node: :out_of_range, then :too_many_children, then :not_in_stack" do
      tree = Widget.new("Column", [], [positioned([top: -1], [text("a"), text("b")])])

      assert Enum.map(errors!(tree), & &1.reason) ==
               [:out_of_range, :too_many_children, :not_in_stack]
    end

    test "Spacer, Expanded and Flexible directly in a Stack or a Wrap are :not_in_flex_parent" do
      for parent <- ["Stack", "Wrap"], type <- ~w(Spacer Expanded Flexible) do
        assert [%{path: [0], field: :type, reason: :not_in_flex_parent} = error] =
                 errors!(Widget.new(parent, [], [Widget.new(type, [])])),
               "#{type} in #{parent}"

        assert error.message =~ "inside a #{parent}"
      end
    end

    test "apply_ops returns :invalid_tree when a Positioned leaves its Stack, and keeps the old HTML" do
      state =
        render!(
          Widget.new("Column", [], [
            stack([positioned([id: "p", top: 4], [text("x")])]),
            wrap([], [])
          ])
        )

      before = HTMLRenderer.html(state)

      for ops <- [
            [{:remove, [0, 0]}, {:insert, [1, 0], positioned([])}],
            [{:insert, [2], positioned([])}],
            [{:insert, [0, 0, 1], "y"}],
            [{:update, [0, 0], %{props: %{set: %{top: -4}, unset: []}}}],
            [{:update, [1], %{props: %{set: %{spacing: -1}, unset: []}}}]
          ] do
        assert {:error, %{reason: :invalid_tree, errors: [_ | _]}} =
                 HTMLRenderer.apply_ops(state, ops),
               inspect(ops)

        assert HTMLRenderer.html(state) == before
      end

      assert {:error, %{reason: :invalid_tree, errors: [%{reason: :not_in_stack}]}} =
               HTMLRenderer.apply_ops(state, [{:insert, [2], positioned([])}])
    end

    # Accessibility

    test "the new divs have no role, aria-*, tabindex or phx-* attribute (1.3.1, 4.1.2, 2.1.1)" do
      for node <-
            all_stacks_tree()
            |> html!()
            |> Floki.parse_fragment!()
            |> Floki.find(".lvn-stack, .lvn-positioned, .lvn-wrap") do
        {"div", attrs, _children} = node
        names = Enum.map(attrs, &elem(&1, 0))
        assert Enum.all?(names, &(&1 in ["id", "class", "style"])), inspect(names)
      end

      html = html!(all_stacks_tree())
      refute html =~ "role="
      refute html =~ "aria-"
      refute html =~ "tabindex"
      refute html =~ "phx-"
    end

    test "buttons in a Stack, a Positioned and a Wrap appear in tree pre-order (1.3.2, 2.4.3)" do
      for {alignment, _class} <- @stack_alignments do
        tree =
          Widget.new("Column", [], [
            stack([alignment: alignment], [
              button("one"),
              positioned([bottom: 0, end: 0], [button("two")])
            ]),
            wrap([alignment: :end, direction: :vertical], [button("three"), button("four")])
          ])

        assert button_ids(html!(tree)) == ["one", "two", "three", "four"]
      end
    end

    test "a Button with an action inside a Positioned in a Stack and in a Wrap keeps its hotkey" do
      alias LiveViewNative.UI.Action
      alias LiveViewNative.UI.Action.Keymap

      {:ok, keymap} =
        Keymap.new([
          Action.new!(id: :save, label: "Save", hotkeys: %{web: "Ctrl+S"}),
          Action.new!(id: :open, label: "Open", hotkeys: %{web: "Ctrl+O"})
        ])

      tree =
        Widget.new("Column", [], [
          stack([
            positioned([top: 0], [
              Widget.new("Button",
                id: "save",
                label: "Save",
                action: "save",
                events: [on_press: "save"]
              )
            ])
          ]),
          wrap([
            Widget.new("Button",
              id: "open",
              label: "Open",
              action: "open",
              events: [on_press: "o"]
            )
          ])
        ])

      {:ok, state} = HTMLRenderer.render(tree, keymap: keymap)
      html = HTMLRenderer.html(state)

      assert html =~
               ~s(<button id="save" class="lvn-button lvn-button--filled" type="button" ) <>
                 ~s(aria-keyshortcuts="Control+S" phx-click="save")

      assert html =~
               ~s(<button id="open" class="lvn-button lvn-button--filled" type="button" ) <>
                 ~s(aria-keyshortcuts="Control+O" phx-click="o")

      assert html =~ ~s(<kbd class="lvn-hotkey" aria-hidden="true">Ctrl+S</kbd>)
    end

    test "a Button inside a Positioned keeps its native element, name and state" do
      for disabled <- [false, true] do
        btn = Widget.new("Button", id: "b", label: "Send", disabled: disabled)
        bare = html!(btn)
        assert String.contains?(html!(stack([positioned([top: 0], [btn])])), bare)
      end
    end

    test "assert_accessible passes and every new widget is :generic and exposed" do
      {:ok, state} = TestRenderer.render(all_stacks_tree(), defs: Widgets.core())
      assert LiveViewNative.UI.Test.assert_accessible(state) == state

      info = TestRenderer.accessibility(state)
      refute Enum.any?(info, & &1.hidden)

      for entry <- info, entry.type in ~w(Stack Positioned Wrap) do
        assert %{role: :generic, name: nil} = entry
      end
    end

    test "the moduledoc documents the stack layout contract" do
      {:docs_v1, _, _, _, %{"en" => moduledoc}, _, _} = Code.fetch_docs(HTMLRenderer)

      names =
        ~w(lvn-stack lvn-positioned lvn-wrap lvn-wrap--horizontal lvn-wrap--vertical
           lvn-wrap--align-start lvn-wrap--align-center lvn-wrap--align-end
           lvn-wrap--align-space-between lvn-wrap--align-space-around
           lvn-wrap--align-space-evenly lvn-wrap--cross-start lvn-wrap--cross-center
           lvn-wrap--cross-end --lvn-top --lvn-bottom --lvn-start --lvn-end
           --lvn-run-spacing :not_in_stack docs/adr/R-021.md) ++
          [".lvn-stack > :focus-within"] ++
          Enum.map(Map.values(@stack_alignments), &"lvn-stack--#{&1}")

      for name <- names do
        assert moduledoc =~ name, name
      end

      for widget <- ~w(Stack Positioned Wrap) do
        assert moduledoc =~ "| `#{widget}` |", widget
      end
    end
  end

  describe "scrolling lists (R-022)" do
    defp scroll(props, children), do: Widget.new("ScrollView", props, children)
    defp list(props, children \\ []), do: Widget.new("ListView", props, children)
    defp item(id, text), do: Widget.new("Text", [id: id], [text])

    defp three_items, do: [item("a", "Milk"), item("b", "Bread"), item("c", "Eggs")]

    defp errors(tree) do
      assert {:error, errors} = HTMLRenderer.render(tree, [])
      Enum.map(errors, &Map.take(&1, [:path, :field, :reason, :prop]))
    end

    defp select(id) do
      ~s(<button class="lvn-list-view__select" type="button" value="#{id}" phx-click="open" ) <>
        ~s(phx-value-lvn_widget="notes" phx-value-lvn_event="on_select">)
    end

    test "a vertical ScrollView without height has no style" do
      assert html!(scroll([label: "Notes"], [item("a", "A")])) ==
               ~s(<div class="lvn-scroll-view lvn-scroll-view--vertical" role="group" ) <>
                 ~s(aria-label="Notes" tabindex="0"><span id="a" class="lvn-text">A</span></div>)
    end

    test "a horizontal ScrollView with height 240 gets --lvn-height:15rem" do
      tree = scroll([id: "s", label: "Notes", direction: :horizontal, height: 240], ["x"])

      assert html!(tree) ==
               ~s(<div id="s" class="lvn-scroll-view lvn-scroll-view--horizontal" role="group" ) <>
                 ~s(aria-label="Notes" tabindex="0" style="--lvn-height:15rem">x</div>)
    end

    test "a vertical ScrollView with height and a horizontal one without it" do
      assert html!(scroll([label: "N", height: 240], [])) ==
               ~s(<div class="lvn-scroll-view lvn-scroll-view--vertical" role="group" ) <>
                 ~s(aria-label="N" tabindex="0" style="--lvn-height:15rem"></div>)

      assert html!(scroll([label: "N", direction: :horizontal], [])) ==
               ~s(<div class="lvn-scroll-view lvn-scroll-view--horizontal" role="group" ) <>
                 ~s(aria-label="N" tabindex="0"></div>)
    end

    test "a static ListView with three keyed Text items" do
      assert html!(list([id: "notes", label: "Notes"], three_items())) ==
               ~s(<ul id="notes" class="lvn-list-view" role="list" aria-label="Notes">) <>
                 ~s(<li id="a" class="lvn-list-view__item"><span class="lvn-text">Milk</span></li>) <>
                 ~s(<li id="b" class="lvn-list-view__item"><span class="lvn-text">Bread</span></li>) <>
                 ~s(<li id="c" class="lvn-list-view__item"><span class="lvn-text">Eggs</span></li>) <>
                 ~s(</ul>)
    end

    test "a static ListView with on_select puts each item in one select button" do
      tree = list([id: "notes", label: "Notes", events: [on_select: "open"]], three_items())

      assert html!(tree) ==
               ~s(<ul id="notes" class="lvn-list-view" role="list" aria-label="Notes">) <>
                 ~s(<li id="a" class="lvn-list-view__item">) <>
                 select("a") <>
                 ~s(<span class="lvn-text">Milk</span></button></li>) <>
                 ~s(<li id="b" class="lvn-list-view__item">) <>
                 select("b") <>
                 ~s(<span class="lvn-text">Bread</span></button></li>) <>
                 ~s(<li id="c" class="lvn-list-view__item">) <>
                 select("c") <>
                 ~s(<span class="lvn-text">Eggs</span></button></li>) <>
                 ~s(</ul>)
    end

    test "height adds lvn-list-view--scroll, and spacing and height go to style in order" do
      tree = list([id: "notes", label: "Notes", spacing: 8, height: 240], [item("a", "A")])

      assert html!(tree) =~
               ~s(<ul id="notes" class="lvn-list-view lvn-list-view--scroll" role="list" ) <>
                 ~s(aria-label="Notes" style="--lvn-spacing:0.5rem;--lvn-height:15rem">)

      assert html!(list([id: "n", label: "N", spacing: 8], [item("a", "A")])) =~
               ~s(<ul id="n" class="lvn-list-view" role="list" aria-label="N" ) <>
                 ~s(style="--lvn-spacing:0.5rem">)
    end

    test "the item root has no id and no id appears twice (4.1.1)" do
      tree =
        scroll([id: "s", label: "Notes"], [
          list([id: "notes", label: "Notes", events: [on_select: "open"]], three_items())
        ])

      doc = tree |> html!() |> Floki.parse_fragment!()
      ids = doc |> Floki.find("[id]") |> Enum.flat_map(&Floki.attribute(&1, "id"))
      assert ids == ["s", "notes", "a", "b", "c"]
      assert Floki.find(doc, "span[id]") == []
    end

    test "every widget type as an item root loses only its id, and a Button keeps its wiring" do
      roots = [
        Widget.new("Column", [id: "i"], ["x"]),
        Widget.new("Row", [id: "i"], ["x"]),
        Widget.new("Text", [id: "i"], ["x"]),
        Widget.new("Button", id: "i", label: "Go", events: [on_press: "go"]),
        Widget.new("Container", [id: "i", padding: 8], ["x"]),
        Widget.new("Padding", [id: "i"], ["x"]),
        Widget.new("Center", [id: "i"], ["x"]),
        Widget.new("Align", [id: "i"], ["x"]),
        Widget.new("SizedBox", [id: "i"], ["x"]),
        Widget.new("Stack", [id: "i"], ["x"]),
        Widget.new("Wrap", [id: "i"], ["x"]),
        Widget.new("ScrollView", [id: "i", label: "S"], ["x"]),
        Widget.new("ListView", [id: "i", label: "L"], [item("j", "x")])
      ]

      for root <- roots do
        html = html!(list([id: "notes", label: "Notes"], [root]))
        alone = html!(root)
        without_id = String.replace(alone, ~s( id="i"), "", global: false)

        assert html ==
                 ~s(<ul id="notes" class="lvn-list-view" role="list" aria-label="Notes">) <>
                   ~s(<li id="i" class="lvn-list-view__item">#{without_id}</li></ul>),
               root.type
      end

      button = Widget.new("Button", id: "i", label: "Go", events: [on_press: "go"])
      html = html!(list([id: "notes", label: "Notes"], [button]))
      assert html =~ ~s(phx-click="go" phx-value-lvn_widget="i" phx-value-lvn_event="on_press")
    end

    test "a stream-mode ListView is an empty phx-update=stream list in html/1" do
      tree = Widget.new("Column", [], [list(id: "notes", label: "Notes", stream: "notes")])

      assert html!(tree) ==
               ~s(<div class="lvn-column"><ul id="notes" class="lvn-list-view" role="list" ) <>
                 ~s(aria-label="Notes" phx-update="stream"></ul></div>)
    end

    test "__segments__/1 splits the HTML around each stream list" do
      stream = list(id: "notes", label: "Notes", stream: "notes")
      tree = Widget.new("Column", [], [stream, item("t", "T")])

      assert [
               ~s(<div class="lvn-column">),
               {:stream, %{id: "notes", stream: "notes", attrs: attrs, list: %Widget{}}},
               ~s(<span id="t" class="lvn-text">T</span></div>)
             ] = HTMLRenderer.__segments__(render!(tree))

      assert attrs == [
               id: "notes",
               class: "lvn-list-view",
               role: "list",
               "aria-label": "Notes",
               style: nil,
               "phx-update": "stream"
             ]

      static = list([id: "notes", label: "Notes"], three_items())
      assert HTMLRenderer.__segments__(render!(static)) == [html!(static)]
    end

    test "render_list_item/3 renders the item without its id, with and without on_select" do
      plain = list(id: "notes", label: "Notes", stream: "notes")
      selectable = list(id: "notes", label: "Notes", stream: "notes", events: [on_select: "open"])

      assert {:ok, html} = HTMLRenderer.render_list_item(plain, item("notes-1", "Milk"), [])
      assert IO.iodata_to_binary(html) == ~s(<span class="lvn-text">Milk</span>)

      assert {:ok, html} = HTMLRenderer.render_list_item(selectable, item("notes-1", "Milk"), [])

      assert IO.iodata_to_binary(html) ==
               ~s(<button class="lvn-list-view__select" type="button" value="notes-1" ) <>
                 ~s(phx-click="open" phx-value-lvn_widget="notes" phx-value-lvn_event="on_select">) <>
                 ~s(<span class="lvn-text">Milk</span></button>)
    end

    test "render_list_item/3 rejects a non-ListView list and bad options" do
      assert_raise ArgumentError, fn ->
        HTMLRenderer.render_list_item(Widget.new("Column", []), item("a", "A"), [])
      end

      list = list(id: "notes", label: "Notes", stream: "notes")

      assert_raise ArgumentError, ~r/render_list_item\/3/, fn ->
        HTMLRenderer.render_list_item(list, item("a", "A"), defs: [])
      end
    end

    test ":missing_id for a ListView without an id, once even with on_select" do
      assert errors(list([label: "Notes"], [item("a", "A")])) ==
               [%{path: [], field: :id, reason: :missing_id}]

      assert errors(list([label: "Notes", events: [on_select: "open"]], [item("a", "A")])) ==
               [%{path: [], field: :id, reason: :missing_id}]
    end

    test ":missing_id for an item without an id and for a bare text item" do
      tree =
        Widget.new("Column", [], [
          list([id: "notes", label: "Notes"], [item("a", "A"), Widget.new("Text", [], ["B"])])
        ])

      assert errors(tree) == [%{path: [0, 1], field: :id, reason: :missing_id}]

      assert errors(list([id: "notes", label: "Notes"], ["text"])) ==
               [%{path: [0], field: :id, reason: :missing_id}]
    end

    test ":children_not_allowed for a stream-mode ListView with children" do
      tree = list([id: "notes", label: "Notes", stream: "notes"], [item("a", "A")])
      assert errors(tree) == [%{path: [], field: :children, reason: :children_not_allowed}]
    end

    test ":nested_interactive for a Button, and for a widget with events, in an on_select item" do
      button = Widget.new("Button", id: "x", label: "Delete")
      row = Widget.new("Row", [id: "r"], [Widget.new("Text", [], ["Milk"]), button])
      tree = list([id: "notes", label: "Notes", events: [on_select: "open"]], [row])

      assert errors(tree) == [%{path: [0, 1], field: :type, reason: :nested_interactive}]

      bound = Widget.new("Button", id: "x", label: "Delete", events: [on_press: "delete"])
      tree = list([id: "notes", label: "Notes", events: [on_select: "open"]], [bound])
      assert errors(tree) == [%{path: [0], field: :events, reason: :nested_interactive}]

      inner = list([id: "inner", label: "Inner", events: [on_select: "x"]], [item("i", "I")])
      wrapper = Widget.new("Column", [id: "w"], [inner])
      tree = list([id: "notes", label: "Notes", events: [on_select: "open"]], [wrapper])
      assert errors(tree) == [%{path: [0, 0], field: :events, reason: :nested_interactive}]
    end

    test ":nested_interactive for a ScrollView (a tab stop) in an on_select item, static or stream" do
      area = scroll([id: "s", label: "Body"], [Widget.new("Text", [], ["Milk"])])
      wrapper = Widget.new("Column", [id: "w"], [area])
      tree = list([id: "notes", label: "Notes", events: [on_select: "open"]], [wrapper])

      assert errors(tree) == [%{path: [0, 0], field: :type, reason: :nested_interactive}]

      # Without on_select the item is no button, so a ScrollView is allowed.
      assert {:ok, _} = HTMLRenderer.render(list([id: "notes", label: "Notes"], [wrapper]), [])

      stream = list(id: "notes", label: "Notes", stream: "notes", events: [on_select: "open"])
      item = Widget.new("Column", [id: "notes-1"], [area])

      assert {:error, [%{path: [0], field: :type, reason: :nested_interactive}]} =
               HTMLRenderer.render_list_item(stream, item, [])
    end

    test ":events_in_stream_item for a stream item with a bound Button, relative to the item" do
      list = list(id: "notes", label: "Notes", stream: "notes")
      bound = Widget.new("Button", id: "x", label: "Delete", events: [on_press: "delete"])
      item = Widget.new("Row", [id: "notes-1"], [Widget.new("Text", [], ["Milk"]), bound])

      assert {:error, [error]} = HTMLRenderer.render_list_item(list, item, [])
      assert %{path: [1], field: :events, reason: :events_in_stream_item} = error
      assert error.message =~ "on_select"

      selectable = %{list | events: %{on_select: "open"}}
      assert {:error, errors} = HTMLRenderer.render_list_item(selectable, item, [])

      assert Enum.map(errors, & &1.reason) == [:nested_interactive, :events_in_stream_item]
    end

    test "render_list_item/3 needs an item id and a valid item" do
      list = list(id: "notes", label: "Notes", stream: "notes")

      assert {:error, [%{path: [], field: :id, reason: :missing_id}]} =
               HTMLRenderer.render_list_item(list, Widget.new("Text", [], ["A"]), [])

      assert {:error, [%{reason: :unknown_widget_type}]} =
               HTMLRenderer.render_list_item(list, Widget.new("Nope", id: "a"), [])
    end

    test ":out_of_range for a negative height or spacing" do
      assert errors(scroll([label: "N", height: -1], [])) ==
               [%{path: [], field: :props, reason: :out_of_range, prop: :height}]

      assert errors(list(id: "n", label: "N", spacing: -1, height: -2)) == [
               %{path: [], field: :props, reason: :out_of_range, prop: :spacing},
               %{path: [], field: :props, reason: :out_of_range, prop: :height}
             ]

      assert {:ok, _} = HTMLRenderer.render(list(id: "n", label: "N", spacing: 0, height: 0), [])
    end

    test ":blank_label for a blank ScrollView or ListView label (4.1.2)" do
      assert errors(scroll([label: " "], [])) ==
               [%{path: [], field: :props, reason: :blank_label, prop: :label}]

      assert errors(list(id: "n", label: "")) ==
               [%{path: [], field: :props, reason: :blank_label, prop: :label}]
    end

    test "round trip: apply_ops after an insert, a delete and a move equals render(new)" do
      old = list([id: "notes", label: "Notes", events: [on_select: "open"]], three_items())
      [a, b, c] = three_items()

      for new_items <- [[a, item("d", "Tea"), b, c], [a, c], [c, a, b]] do
        new = %{old | children: new_items}
        assert {:ok, patched} = HTMLRenderer.apply_ops(render!(old), Diff.diff(old, new))
        assert HTMLRenderer.html(patched) == html!(new)

        ids =
          patched
          |> HTMLRenderer.html()
          |> Floki.parse_fragment!()
          |> Floki.find("li")
          |> Enum.flat_map(&Floki.attribute(&1, "id"))

        assert ids == Enum.map(new_items, & &1.id)
      end
    end

    test "role and aria-label on both widgets (1.3.1, 4.1.2)" do
      tree = scroll([label: "Area"], [list([id: "notes", label: "Notes"], three_items())])
      doc = tree |> html!() |> Floki.parse_fragment!()

      assert [area] = Floki.find(doc, "div.lvn-scroll-view")
      assert Floki.attribute(area, "role") == ["group"]
      assert Floki.attribute(area, "aria-label") == ["Area"]

      assert [ul] = Floki.find(doc, "ul")
      assert Floki.attribute(ul, "role") == ["list"]
      assert Floki.attribute(ul, "aria-label") == ["Notes"]
      assert length(Floki.find(ul, "li")) == 3
    end

    test "tabindex=0 only on ScrollView; no aria-hidden, aria-selected or key handler" do
      tree =
        scroll([label: "Area"], [
          list([id: "notes", label: "Notes", events: [on_select: "open"]], three_items()),
          scroll([label: "Inner", direction: :horizontal], [item("x", "X")])
        ])

      html = html!(tree)
      doc = Floki.parse_fragment!(html)
      tabbed = Floki.find(doc, "[tabindex]")

      assert length(tabbed) == 2

      for node <- tabbed do
        assert Floki.attribute(node, "tabindex") == ["0"]
        assert Floki.attribute(node, "class") |> hd() =~ "lvn-scroll-view"
      end

      for forbidden <- ~w(aria-hidden aria-selected onkey phx-keydown phx-keyup accesskey) do
        refute html =~ forbidden, forbidden
      end

      for button <- Floki.find(doc, "button") do
        assert Floki.attribute(button, "type") == ["button"]
        assert Floki.attribute(button, "disabled") == []
      end
    end

    test "selectable items are buttons named by their text, in tree order (2.1.1, 2.4.3)" do
      tree = list([id: "notes", label: "Notes", events: [on_select: "open"]], three_items())
      buttons = tree |> html!() |> Floki.parse_fragment!() |> Floki.find("button")

      assert Enum.map(buttons, &Floki.text/1) == ["Milk", "Bread", "Eggs"]
      assert Enum.flat_map(buttons, &Floki.attribute(&1, "value")) == ["a", "b", "c"]
      assert Enum.flat_map(buttons, &Floki.attribute(&1, "phx-click")) == ~w(open open open)
    end

    test "the new HTML has no px length (1.4.4)" do
      tree =
        scroll([label: "A", height: 240], [
          list([id: "notes", label: "N", spacing: 8, height: 120], three_items())
        ])

      refute html!(tree) =~ "px"
    end

    test "a Button with action in a static ListView without on_select keeps its hotkey (2.1.4)" do
      alias LiveViewNative.UI.Action
      alias LiveViewNative.UI.Action.Keymap

      {:ok, keymap} =
        Keymap.new([Action.new!(id: :save, label: "Save", hotkeys: %{web: "Ctrl+S"})])

      button =
        Widget.new("Button",
          id: "save",
          label: "Save",
          action: "save",
          events: [on_press: "save"]
        )

      tree = list([id: "notes", label: "Notes"], [Widget.new("Row", [id: "r"], [button])])

      assert {:ok, state} = HTMLRenderer.render(tree, keymap: keymap)
      html = HTMLRenderer.html(state)

      assert html =~ ~s(aria-keyshortcuts="Control+S")
      assert html =~ ~s(<kbd class="lvn-hotkey" aria-hidden="true">Ctrl+S</kbd>)

      assert html =~
               ~s(<li id="r" class="lvn-list-view__item"><div class="lvn-row"><button id="save")
    end

    test "assert_accessible passes for a ScrollView holding a selectable static ListView" do
      tree =
        scroll([id: "s", label: "Notes"], [
          list([id: "notes", label: "Notes", events: [on_select: "open"]], three_items())
        ])

      {:ok, state} = TestRenderer.render(tree, defs: Widgets.core())
      assert LiveViewNative.UI.Test.assert_accessible(state) == state
    end

    test "the moduledoc documents the scrolling list contract" do
      {:docs_v1, _, _, _, %{"en" => moduledoc}, _, _} = Code.fetch_docs(HTMLRenderer)

      names =
        ~w(lvn-scroll-view lvn-scroll-view--vertical lvn-scroll-view--horizontal lvn-list-view
           lvn-list-view--scroll lvn-list-view__item lvn-list-view__select phx-update
           :nested_interactive :events_in_stream_item :children_not_allowed
           docs/adr/R-022.md) ++
          [~s(role="list"), ~s(role="group"), ~s(tabindex="0"), "aria-selected", "VoiceOver"]

      for name <- names do
        assert moduledoc =~ name, name
      end

      for widget <- ~w(ScrollView ListView) do
        assert moduledoc =~ "| `#{widget}` |", widget
      end
    end
  end

  describe "grids (R-023)" do
    defp grid(props, children \\ []), do: Widget.new("GridView", props, children)

    defp grid_li(id, inner), do: ~s(<li id="#{id}" class="lvn-grid-view__item">#{inner}</li>)

    defp grid_items_html do
      grid_li("a", ~s(<span class="lvn-text">Milk</span>)) <>
        grid_li("b", ~s(<span class="lvn-text">Bread</span>)) <>
        grid_li("c", ~s(<span class="lvn-text">Eggs</span>))
    end

    defp grid_button(id, opts \\ []) do
      Widget.new("Button", [id: id, label: String.upcase(id), events: [on_press: id]] ++ opts)
    end

    test "columns: 3 with three keyed Text items" do
      assert html!(grid([id: "photos", label: "Photos", columns: 3], three_items())) ==
               ~s(<ul id="photos" class="lvn-grid-view lvn-grid-view--columns" role="list" ) <>
                 ~s(aria-label="Photos" style="--lvn-columns:3">) <>
                 grid_items_html() <> ~s(</ul>)
    end

    test "max_item_extent: 200 gives the extent class and --lvn-max-extent:12.5rem" do
      assert html!(grid([id: "photos", label: "Photos", max_item_extent: 200], three_items())) ==
               ~s(<ul id="photos" class="lvn-grid-view lvn-grid-view--extent" role="list" ) <>
                 ~s(aria-label="Photos" style="--lvn-max-extent:12.5rem">) <>
                 grid_items_html() <> ~s(</ul>)
    end

    test "spacing and run_spacing follow the layout property in style, in both modes" do
      columns = grid(id: "g", label: "G", columns: 3, spacing: 8, run_spacing: 12)

      assert html!(columns) ==
               ~s(<ul id="g" class="lvn-grid-view lvn-grid-view--columns" role="list" ) <>
                 ~s(aria-label="G" style="--lvn-columns:3;--lvn-spacing:0.5rem;) <>
                 ~s(--lvn-run-spacing:0.75rem"></ul>)

      extent = grid(id: "g", label: "G", max_item_extent: 200, spacing: 8, run_spacing: 12)

      assert html!(extent) ==
               ~s(<ul id="g" class="lvn-grid-view lvn-grid-view--extent" role="list" ) <>
                 ~s(aria-label="G" style="--lvn-max-extent:12.5rem;--lvn-spacing:0.5rem;) <>
                 ~s(--lvn-run-spacing:0.75rem"></ul>)

      assert html!(grid(id: "g", label: "G", columns: 2, run_spacing: 16)) =~
               ~s(style="--lvn-columns:2;--lvn-run-spacing:1rem")
    end

    test "each li carries its child's id, the child root has none, no id twice (4.1.1)" do
      tree =
        Widget.new("Column", [id: "page"], [
          grid([id: "photos", label: "Photos", columns: 2], [
            Widget.new("Container", [id: "a", padding: 8], [item("t", "Milk")]),
            grid_button("b")
          ])
        ])

      doc = tree |> html!() |> Floki.parse_fragment!()
      ids = doc |> Floki.find("[id]") |> Enum.flat_map(&Floki.attribute(&1, "id"))

      assert ids == ["page", "photos", "a", "t", "b"]
      assert ids == Enum.uniq(ids)

      items = Floki.find(doc, "li.lvn-grid-view__item")
      assert Enum.flat_map(items, &Floki.attribute(&1, "id")) == ["a", "b"]
      assert Floki.find(doc, "div.lvn-container[id]") == []
      assert Floki.find(doc, "button[id]") == []

      # The Button keeps its wiring, which names it by id.
      assert html!(tree) =~ ~s(phx-value-lvn_widget="b")
    end

    test ":blank_label for a whitespace label (4.1.2)" do
      assert errors(grid(id: "g", label: "  ", columns: 2)) ==
               [%{path: [], field: :props, reason: :blank_label, prop: :label}]

      assert {:error, [%{message: message}]} =
               HTMLRenderer.render(grid(id: "g", label: "", columns: 2), [])

      assert message =~ "grid"
    end

    test ":missing_id for a grid without an id, a widget item and a bare text item" do
      assert errors(grid(label: "G", columns: 2)) ==
               [%{path: [], field: :id, reason: :missing_id}]

      tree =
        Widget.new("Column", [], [
          grid([id: "g", label: "G", columns: 2], [item("a", "A"), Widget.new("Text", [], ["B"])])
        ])

      assert errors(tree) == [%{path: [0, 1], field: :id, reason: :missing_id}]

      assert {:error, [%{message: message}]} =
               HTMLRenderer.render(grid([id: "g", label: "G", columns: 2], ["text"]), [])

      assert message =~ "GridView"

      assert errors(grid([id: "g", label: "G", columns: 2], ["text"])) ==
               [%{path: [0], field: :id, reason: :missing_id}]

      # A grid that is itself a grid item without an id gets one error.
      nested = grid([id: "g", label: "G", columns: 2], [grid(label: "Inner", columns: 1)])
      assert errors(nested) == [%{path: [0], field: :id, reason: :missing_id}]
    end

    test ":out_of_range for columns 0, max_item_extent 0, spacing -1 and run_spacing -1" do
      assert errors(grid(id: "g", label: "G", columns: 0, spacing: -1, run_spacing: -1)) == [
               %{path: [], field: :props, reason: :out_of_range, prop: :columns},
               %{path: [], field: :props, reason: :out_of_range, prop: :spacing},
               %{path: [], field: :props, reason: :out_of_range, prop: :run_spacing}
             ]

      assert errors(grid(id: "g", label: "G", max_item_extent: 0)) ==
               [%{path: [], field: :props, reason: :out_of_range, prop: :max_item_extent}]

      assert {:ok, _} =
               HTMLRenderer.render(
                 grid(id: "g", label: "G", columns: 1, spacing: 0, run_spacing: 0),
                 []
               )

      assert {:ok, _} = HTMLRenderer.render(grid(id: "g", label: "G", max_item_extent: 1), [])
    end

    test ":invalid_grid_layout when both modes are set and when neither is" do
      assert errors(grid(id: "g", label: "G", columns: 2, max_item_extent: 200)) ==
               [%{path: [], field: :props, reason: :invalid_grid_layout}]

      assert errors(Widget.new("Column", [], [grid(id: "g", label: "G")])) ==
               [%{path: [0], field: :props, reason: :invalid_grid_layout}]

      assert {:error, [both]} =
               HTMLRenderer.render(grid(id: "g", label: "G", columns: 2, max_item_extent: 9), [])

      assert both.message =~ "got both"

      assert {:error, [neither]} = HTMLRenderer.render(grid(id: "g", label: "G"), [])
      assert neither.message =~ "got neither"
      assert neither.message =~ ":columns"
      assert neither.message =~ ":max_item_extent"
    end

    test ":out_of_range comes before :invalid_grid_layout on the same node" do
      assert errors(grid(id: "g", label: "G", columns: 0, max_item_extent: 5)) == [
               %{path: [], field: :props, reason: :out_of_range, prop: :columns},
               %{path: [], field: :props, reason: :invalid_grid_layout}
             ]
    end

    test ":not_in_flex_parent for a direct Expanded and :not_in_stack for a direct Positioned" do
      expanded = Widget.new("Expanded", [id: "e"], [item("t", "T")])

      assert errors(grid([id: "g", label: "G", columns: 2], [expanded])) ==
               [%{path: [0], field: :type, reason: :not_in_flex_parent}]

      positioned = Widget.new("Positioned", [id: "p"], [item("t", "T")])

      assert errors(grid([id: "g", label: "G", columns: 2], [positioned])) ==
               [%{path: [0], field: :type, reason: :not_in_stack}]
    end

    test "a Button in a grid inside an on_select ListView item is still :nested_interactive" do
      inner = grid([id: "g", label: "G", columns: 2], [Widget.new("Button", id: "x", label: "X")])
      tree = list([id: "notes", label: "Notes", events: [on_select: "open"]], [inner])

      assert errors(tree) == [%{path: [0, 0], field: :type, reason: :nested_interactive}]
    end

    test "a bound Button in a grid inside a stream item is still :events_in_stream_item" do
      stream = list(id: "notes", label: "Notes", stream: "notes")
      bound = Widget.new("Button", id: "x", label: "Delete", events: [on_press: "delete"])
      inner = grid([id: "notes-1", label: "Tools", columns: 2], [bound])

      assert {:error, [%{path: [0], field: :events, reason: :events_in_stream_item}]} =
               HTMLRenderer.render_list_item(stream, inner, [])
    end

    test "round trip: insert, delete and move of keyed items, and a switch of layout" do
      old = grid([id: "photos", label: "Photos", columns: 3], three_items())
      [a, b, c] = three_items()

      for new_items <- [[a, item("d", "Tea"), b, c], [a, c], [c, a, b]] do
        new = %{old | children: new_items}
        assert {:ok, patched} = HTMLRenderer.apply_ops(render!(old), Diff.diff(old, new))
        assert HTMLRenderer.html(patched) == html!(new)

        ids =
          patched
          |> HTMLRenderer.html()
          |> Floki.parse_fragment!()
          |> Floki.find("li")
          |> Enum.flat_map(&Floki.attribute(&1, "id"))

        assert ids == Enum.map(new_items, & &1.id)
      end

      switched = grid([id: "photos", label: "Photos", max_item_extent: 200], three_items())
      assert {:ok, patched} = HTMLRenderer.apply_ops(render!(old), Diff.diff(old, switched))
      assert HTMLRenderer.html(patched) == html!(switched)
      assert HTMLRenderer.html(patched) =~ "lvn-grid-view--extent"

      both = grid([id: "photos", label: "Photos", columns: 3, max_item_extent: 200], [])

      assert {:error, %{reason: :invalid_tree, errors: [%{reason: :invalid_grid_layout}]}} =
               HTMLRenderer.apply_ops(render!(old), Diff.diff(old, both))
    end

    test "role=list and aria-label on the ul, only li children (1.3.1, 4.1.2)" do
      tree = grid([id: "photos", label: "Photos", max_item_extent: 200], three_items())
      html = html!(tree)
      doc = Floki.parse_fragment!(html)

      assert [{"ul", _attrs, children} = ul] = doc
      assert Floki.attribute(ul, "role") == ["list"]
      assert Floki.attribute(ul, "aria-label") == ["Photos"]
      assert length(children) == 3
      assert Enum.all?(children, &match?({"li", _, _}, &1))

      for forbidden <-
            ~w(tabindex aria-hidden onkey phx-keydown phx-keyup accesskey phx-click) ++
              [~s(role="grid"), "gridcell", ~s(role="row")] do
        refute html =~ forbidden, forbidden
      end
    end

    test "li elements and the buttons inside them follow tree order (1.3.2, 2.4.3)" do
      tree =
        grid([id: "g", label: "Tools", columns: 2], [
          item("a", "First"),
          Widget.new("Row", [id: "r1"], [grid_button("one")]),
          item("b", "Middle"),
          Widget.new("Row", [id: "r2"], [grid_button("two")])
        ])

      doc = tree |> html!() |> Floki.parse_fragment!()

      assert doc |> Floki.find("li") |> Enum.flat_map(&Floki.attribute(&1, "id")) ==
               ["a", "r1", "b", "r2"]

      assert doc |> Floki.find("button") |> Enum.map(&Floki.text/1) == ["ONE", "TWO"]
    end

    test "a Button with action in an item keeps its hotkey (2.1.4)" do
      alias LiveViewNative.UI.Action
      alias LiveViewNative.UI.Action.Keymap

      {:ok, keymap} =
        Keymap.new([Action.new!(id: :save, label: "Save", hotkeys: %{web: "Ctrl+S"})])

      button =
        Widget.new("Button",
          id: "save",
          label: "Save",
          action: "save",
          events: [on_press: "save"]
        )

      tree = grid([id: "g", label: "G", columns: 2], [Widget.new("Row", [id: "r"], [button])])

      assert {:ok, state} = HTMLRenderer.render(tree, keymap: keymap)
      html = HTMLRenderer.html(state)

      assert html =~ ~s(aria-keyshortcuts="Control+S")
      assert html =~ ~s(<kbd class="lvn-hotkey" aria-hidden="true">Ctrl+S</kbd>)

      assert html =~
               ~s(<li id="r" class="lvn-grid-view__item"><div class="lvn-row"><button id="save")
    end

    test "the new HTML has no px length; every length is rem (1.4.4)" do
      for props <- [
            [columns: 3, spacing: 8, run_spacing: 12],
            [max_item_extent: 200.5, spacing: 4, run_spacing: 6]
          ] do
        html = html!(grid([id: "g", label: "G"] ++ props, three_items()))
        refute html =~ "px"
        assert html =~ "rem"
      end
    end

    test "the moduledoc documents the grid contract" do
      {:docs_v1, _, _, _, %{"en" => moduledoc}, _, _} = Code.fetch_docs(HTMLRenderer)

      names =
        ~w(lvn-grid-view lvn-grid-view--columns lvn-grid-view--extent lvn-grid-view__item
           --lvn-columns --lvn-max-extent :invalid_grid_layout docs/adr/R-023.md) ++
          [~s(role="grid")]

      for name <- names do
        assert moduledoc =~ name, name
      end

      assert moduledoc =~ "| `GridView` |"
      # R-024 adds the labelled `Icon` as a fourth exception, R-025 the
      # icon-only buttons as a fifth, R-026 the `Switch` role as a sixth,
      # R-028 the `Form`'s aria-label and its summary's role="alert".
      assert moduledoc =~ "eight exceptions"
    end
  end

  describe "adaptive and safe areas (R-093)" do
    alias LiveViewNative.UI.{Action, Environment}
    alias LiveViewNative.UI.Action.Keymap
    alias LiveViewNativeTest.UI.AdaptiveAppLive

    defp size(width, input, insets \\ %{}) do
      {:ok, env} = Environment.new(width: width, input: input, insets: insets)
      env
    end

    defp adaptive_html!(tree, env, keymap \\ nil) do
      {:ok, state} = HTMLRenderer.render(tree, keymap: keymap, environment: env)
      HTMLRenderer.html(state)
    end

    defp fixture_html!(env),
      do: adaptive_html!(AdaptiveAppLive.tree(), env, AdaptiveAppLive.keymap())

    defp two_layouts do
      Widget.new("Adaptive", [id: "a"], [
        Widget.new("AdaptiveLayout", [], [Widget.new("Text", [id: "d"], ["Narrow"])]),
        Widget.new("AdaptiveLayout", [min_width: :expanded], [
          Widget.new("Text", [id: "w"], ["Wide"])
        ])
      ])
    end

    defp safe(props, children \\ [Widget.new("Text", [], ["Hi"])]),
      do: Widget.new("SafeArea", [id: "s"] ++ props, children)

    defp wrappers(html) do
      {:ok, doc} = Floki.parse_fragment(html)
      Floki.find(doc, ".lvn-adaptive, .lvn-adaptive-layout, .lvn-safe-area")
    end

    defp layout_keymap do
      {:ok, keymap} =
        Keymap.new([Action.new!(id: :save, label: "Save", hotkeys: %{web: "Ctrl+S"})])

      keymap
    end

    # `per_layout` Buttons naming the action "save" in the default layout
    # (ids "save", "save-2", ...) and one in the expanded layout.
    defp save_in_layouts(per_layout) do
      button = fn id ->
        Widget.new("Button", id: id, label: "Save", action: "save", events: [on_press: "save"])
      end

      ids =
        Enum.map(1..per_layout, fn
          1 -> "save"
          n -> "save-#{n}"
        end)

      Widget.new("Adaptive", [id: "a"], [
        Widget.new("AdaptiveLayout", [], [Widget.new("Column", [], Enum.map(ids, button))]),
        Widget.new("AdaptiveLayout", [min_width: :expanded], [button.("save")])
      ])
    end

    test "an Adaptive renders only the chosen layout, with the width class and input" do
      assert adaptive_html!(two_layouts(), size(360, :touch)) ==
               ~s(<div id="a" class="lvn-adaptive" data-lvn-width="compact" data-lvn-input="touch">) <>
                 ~s(<div class="lvn-adaptive-layout"><span id="d" class="lvn-text">Narrow</span>) <>
                 "</div></div>"

      assert adaptive_html!(two_layouts(), size(800, :touch)) ==
               ~s(<div id="a" class="lvn-adaptive" data-lvn-width="medium" data-lvn-input="touch">) <>
                 ~s(<div class="lvn-adaptive-layout"><span id="d" class="lvn-text">Narrow</span>) <>
                 "</div></div>"

      assert adaptive_html!(two_layouts(), size(1280, :pointer)) ==
               ~s(<div id="a" class="lvn-adaptive" data-lvn-width="expanded" ) <>
                 ~s(data-lvn-input="pointer"><div class="lvn-adaptive-layout">) <>
                 ~s(<span id="w" class="lvn-text">Wide</span></div></div>)
    end

    test "without :environment the compact touch layout is rendered" do
      {:ok, state} = HTMLRenderer.render(two_layouts(), [])
      assert state.environment == Environment.default()
      assert HTMLRenderer.html(state) =~ ~s(data-lvn-width="compact" data-lvn-input="touch")
      assert HTMLRenderer.html(state) =~ "Narrow"
      assert HTMLRenderer.render_to_string(two_layouts()) == {:ok, HTMLRenderer.html(state)}
    end

    test "SafeArea with defaults, with disabled edges and with a minimum" do
      assert adaptive_html!(safe([]), Environment.default()) ==
               ~s(<div id="s" class="lvn-safe-area"><span class="lvn-text">Hi</span></div>)

      assert adaptive_html!(safe(bottom: false, left: false), Environment.default()) ==
               ~s(<div id="s" class="lvn-safe-area lvn-safe-area--no-bottom ) <>
                 ~s(lvn-safe-area--no-left"><span class="lvn-text">Hi</span></div>)

      assert adaptive_html!(safe(top: false, right: false), Environment.default()) =~
               ~s(class="lvn-safe-area lvn-safe-area--no-top lvn-safe-area--no-right")

      assert adaptive_html!(safe(minimum: 16), Environment.default()) ==
               ~s(<div id="s" class="lvn-safe-area" style="--lvn-safe-minimum:1rem">) <>
                 ~s(<span class="lvn-text">Hi</span></div>)

      assert adaptive_html!(safe(minimum: 0), Environment.default()) =~
               ~s(<div id="s" class="lvn-safe-area">)
    end

    test "the fixture at phone, tablet and desktop size holds only the chosen layout's widgets" do
      for {env, marker, width, input} <- [
            {size(360, :touch, %{top: 47, bottom: 34}), "layout-default", "compact", "touch"},
            {size(800, :touch, %{top: 24, bottom: 20}), "layout-medium", "medium", "touch"},
            {size(1280, :pointer), "layout-expanded-pointer", "expanded", "pointer"}
          ] do
        html = fixture_html!(env)
        {:ok, doc} = Floki.parse_fragment(html)

        assert [adaptive] = Floki.find(doc, "#main.lvn-adaptive")
        assert Floki.attribute(adaptive, "data-lvn-width") == [width]
        assert Floki.attribute(adaptive, "data-lvn-input") == [input]
        assert length(Floki.find(doc, ".lvn-adaptive-layout")) == 1

        ids = doc |> Floki.find("[id]") |> Enum.flat_map(&Floki.attribute(&1, "id"))
        assert marker in ids

        for other <- ~w(layout-default layout-medium layout-expanded layout-expanded-pointer),
            other != marker do
          refute other in ids, "#{marker}: #{other}"
        end

        # No id appears twice, and the Save hotkey appears once.
        assert ids == Enum.uniq(ids)
        assert length(Floki.find(doc, "[aria-keyshortcuts]")) == 1
        assert Floki.attribute(Floki.find(doc, "#save"), "aria-keyshortcuts") == ["Control+S"]
      end
    end

    test "the wrappers add no role, aria-*, tabindex or phx-* and no px (1.3.1, 2.4.3, 4.1.2)" do
      for env <- [size(360, :touch), size(800, :touch), size(1280, :pointer)] do
        html = fixture_html!(env)
        nodes = wrappers(html)
        assert length(nodes) == 3

        for {_tag, attrs, _children} <- nodes, {name, _value} <- attrs do
          refute name in ["role", "tabindex", "hidden", "style"], name
          refute String.starts_with?(name, "aria-"), name
          refute String.starts_with?(name, "phx-"), name
        end
      end

      for props <- [[], [minimum: 16], [minimum: 8.5, top: false]] do
        refute adaptive_html!(safe(props), Environment.default()) =~ "px"
      end
    end

    test "layouts that are not chosen are absent from the HTML, not hidden (1.3.1, 4.1.2)" do
      html = fixture_html!(size(360, :touch))
      refute html =~ ~s(id="hint")
      refute html =~ "display"
      refute html =~ ~r/\shidden[\s>=]/
      # The only aria-hidden is the visual hotkey hint inside the button.
      assert Regex.scan(~r/aria-hidden="true"/, html) |> length() == 1
      assert html =~ ~s(<kbd class="lvn-hotkey" aria-hidden="true">)
      assert length(Regex.scan(~r/id="save"/, html)) == 1
    end

    test ":out_of_range for a negative SafeArea minimum" do
      assert {:error, [%{path: [], field: :props, reason: :out_of_range, prop: :minimum}]} =
               HTMLRenderer.render(safe(minimum: -1), [])
    end

    test ":too_many_children for a SafeArea and an AdaptiveLayout" do
      two = [Widget.new("Text", [], ["a"]), Widget.new("Text", [], ["b"])]

      assert {:error, [%{path: [], reason: :too_many_children}]} =
               HTMLRenderer.render(safe([], two), [])

      tree = Widget.new("Adaptive", [id: "a"], [Widget.new("AdaptiveLayout", [], two)])

      assert {:error, [%{path: [0], field: :children, reason: :too_many_children}]} =
               HTMLRenderer.render(tree, [])
    end

    test "Adaptive structure errors are render errors with the Adaptive's path" do
      layout = fn props -> Widget.new("AdaptiveLayout", props, []) end

      cases = [
        {Widget.new("Adaptive", [id: "a"], [layout.(min_width: :medium)]),
         :missing_default_layout},
        {Widget.new("Adaptive", [id: "a"], [layout.([]), layout.([])]),
         :multiple_default_layouts},
        {Widget.new("Adaptive", [id: "a"], [
           layout.([]),
           layout.(input: :pointer),
           layout.(input: :pointer)
         ]), :duplicate_layout_conditions},
        {Widget.new("Adaptive", [id: "a"], [layout.([]), Widget.new("Text", [], ["x"])]),
         :invalid_adaptive_child},
        {Widget.new("Adaptive", [], [layout.([])]), :missing_id}
      ]

      results =
        Enum.map(cases, fn {adaptive, _reason} ->
          tree = Widget.new("Column", [], [Widget.new("Text", [], ["t"]), adaptive])
          {:error, errors} = HTMLRenderer.render(tree, [])
          Enum.map(errors, &{&1.path, &1.reason})
        end)

      assert results == Enum.map(cases, fn {_adaptive, reason} -> [{[1], reason}] end)

      assert {:error, [%{path: [0], reason: :not_in_adaptive}]} =
               HTMLRenderer.render(Widget.new("Column", [], [layout.([])]), [])
    end

    test ":adaptive_in_stream_item via render_list_item/3" do
      list = Widget.new("ListView", id: "notes", label: "Notes", stream: "notes")

      item =
        Widget.new("Adaptive", [id: "notes-1"], [
          Widget.new("AdaptiveLayout", [], [Widget.new("Text", [], ["Milk"])])
        ])

      assert {:error, errors} = HTMLRenderer.render_list_item(list, item, [])

      assert Enum.map(errors, &{&1.path, &1.field, &1.reason}) == [
               {[], :type, :adaptive_in_stream_item},
               {[0], :type, :adaptive_in_stream_item}
             ]

      assert hd(errors).message =~ "outside the ListView"
    end

    test ":stream_in_adaptive for a stream ListView inside an AdaptiveLayout" do
      stream_list = Widget.new("ListView", id: "notes", label: "Notes", stream: "notes")

      tree =
        Widget.new("Adaptive", [id: "a"], [
          Widget.new("AdaptiveLayout", [], [Widget.new("Column", [], [stream_list])])
        ])

      assert {:error, [error]} = HTMLRenderer.render(tree, [])

      assert %{path: [0, 0, 0], field: :props, reason: :stream_in_adaptive, prop: :stream} =
               error

      assert error.message =~ "outside the Adaptive"

      # A stream list next to the Adaptive is fine.
      ok =
        Widget.new("Column", [], [
          stream_list,
          Widget.new("Adaptive", [id: "a"], [Widget.new("AdaptiveLayout", [], [])])
        ])

      assert {:ok, _state} = HTMLRenderer.render(ok, [])
    end

    test "the same action in two layouts renders; twice in one layout is :duplicate_action" do
      for env <- [size(360, :touch), size(1280, :pointer)] do
        html = adaptive_html!(save_in_layouts(1), env, layout_keymap())
        assert html =~ ~s(aria-keyshortcuts="Control+S")
      end

      assert {:error, [%{path: [0, 0, 1], reason: :duplicate_action, first_path: [0, 0, 0]}]} =
               HTMLRenderer.render(save_in_layouts(2), keymap: layout_keymap())
    end

    test "an error in a layout that is not chosen is still reported, at every size" do
      tree =
        Widget.new("Adaptive", [id: "a"], [
          Widget.new("AdaptiveLayout", [], [Widget.new("Text", [], ["ok"])]),
          Widget.new("AdaptiveLayout", [min_width: :expanded], [Widget.new("Button", label: " ")])
        ])

      for env <- [size(360, :touch), size(1280, :pointer)] do
        assert {:error, [%{path: [1, 0], reason: :blank_label}]} =
                 HTMLRenderer.render(tree, environment: env)
      end
    end

    test ":environment is checked; :keymap and :environment come in any order" do
      tree = Widget.new("Column")

      for bad <- [:bad, %{width: 360}, %Environment{width: -5}, %Environment{width: 2000}] do
        assert_raise ArgumentError,
                     ~r/takes no options other than :keymap and :environment/,
                     fn ->
                       HTMLRenderer.render(tree, environment: bad)
                     end
      end

      assert_raise ArgumentError, fn ->
        HTMLRenderer.render(tree, environment: Environment.default(), environment: nil)
      end

      env = size(1280, :pointer)
      {:ok, a} = HTMLRenderer.render(tree, keymap: layout_keymap(), environment: env)
      {:ok, b} = HTMLRenderer.render(tree, environment: env, keymap: layout_keymap())
      assert a == b
      assert a.environment == env
    end

    test "round trip: apply_ops re-resolves with the state's environment" do
      old = two_layouts()

      new =
        Widget.new("Adaptive", [id: "a"], [
          Widget.new("AdaptiveLayout", [], [Widget.new("Text", [id: "d"], ["Narrower"])]),
          Widget.new("AdaptiveLayout", [min_width: :expanded], [
            Widget.new("Text", [id: "w"], ["Wider"])
          ])
        ])

      for env <- [size(360, :touch), size(1280, :pointer)] do
        {:ok, state} = HTMLRenderer.render(old, environment: env)
        {:ok, patched} = HTMLRenderer.apply_ops(state, Diff.diff(old, new))
        {:ok, fresh} = HTMLRenderer.render(new, environment: env)
        assert HTMLRenderer.html(patched) == HTMLRenderer.html(fresh)
        assert patched.tree == new
      end
    end

    test "the moduledoc documents the adaptive contract" do
      {:docs_v1, _, _, _, %{"en" => moduledoc}, _, _} = Code.fetch_docs(HTMLRenderer)

      for name <-
            ~w(lvn-adaptive lvn-adaptive-layout lvn-safe-area lvn-safe-area--no-top
               --lvn-safe-minimum data-lvn-width data-lvn-input :stream_in_adaptive
               :adaptive_in_stream_item docs/adr/R-093.md) ++
              ["| `Adaptive` |", "| `SafeArea` |"] do
        assert moduledoc =~ name, name
      end
    end
  end

  describe "forms (R-028)" do
    defp signup(changeset, children \\ nil) do
      Widget.new(
        "Form",
        [
          id: "signup",
          label: "Sign up",
          submit_label: "Send",
          changeset: changeset,
          events: [on_submit: "save"]
        ],
        children ||
          [
            Widget.new("TextField", id: "email", label: "Email", events: [on_change: "email"]),
            Widget.new("Checkbox", id: "terms", label: "Terms", events: [on_change: "terms"])
          ]
      )
    end

    @invalid %{valid?: false, action: :validate, errors: [email: {"can't be blank", []}]}

    test "the exact HTML of a valid form" do
      assert html!(signup(%{valid?: true, errors: []})) ==
               ~s(<form id="signup" class="lvn-form" aria-label="Sign up" ) <>
                 ~s(phx-submit="[[&quot;push&quot;,{&quot;event&quot;:&quot;save&quot;,&quot;value&quot;:) <>
                 ~s({&quot;lvn_event&quot;:&quot;on_submit&quot;,&quot;lvn_widget&quot;:&quot;signup&quot;}}]]">) <>
                 ~s(<label class="lvn-text-field"><span class="lvn-text-field__label">Email</span>) <>
                 ~s(<input id="email" class="lvn-text-field__input" type="text" name="email" value="" ) <>
                 ~s(phx-change="[[&quot;push&quot;,{&quot;event&quot;:&quot;email&quot;,&quot;value&quot;:) <>
                 ~s({&quot;lvn_event&quot;:&quot;on_change&quot;,&quot;lvn_value_name&quot;:&quot;email&quot;,) <>
                 ~s(&quot;lvn_widget&quot;:&quot;email&quot;}}]]"></label>) <>
                 checkbox_html() <>
                 ~s(<button class="lvn-button lvn-button--filled lvn-form__submit" type="submit">) <>
                 ~s(Send</button></form>)
    end

    test "the exact HTML of an invalid form with errors shown" do
      html = html!(signup(@invalid))

      assert html =~
               ~s(<input id="email" class="lvn-text-field__input" type="text" name="email" value="" ) <>
                 ~s(aria-invalid="true" aria-describedby="email-error" phx-change=)

      assert html =~
               ~s(</label><p class="lvn-form__error" id="email-error">can&#39;t be blank</p>)

      assert html =~ checkbox_html()

      assert html =~
               ~s(<div class="lvn-form__summary" role="alert"><ul class="lvn-form__summary-list">) <>
                 ~s(<li><a class="lvn-form__summary-link" href="#email">Email: can&#39;t be blank</a></li>) <>
                 ~s(</ul></div><button class="lvn-button lvn-button--filled lvn-form__submit" ) <>
                 ~s(type="submit" aria-disabled="true">Send</button></form>)

      assert html =~
               ~s({&quot;lvn_event&quot;:&quot;on_submit&quot;,&quot;lvn_widget&quot;:&quot;signup&quot;}}],) <>
                 ~s([&quot;focus&quot;,{&quot;to&quot;:&quot;#email&quot;}]]")
    end

    test "apply_ops/2 gives the same HTML as a fresh render when errors appear and go" do
      hidden = signup(%{@invalid | action: nil})
      shown = signup(@invalid)
      valid = signup(%{valid?: true, errors: [], action: :validate})

      for {old, new} <- [{hidden, shown}, {shown, valid}, {valid, hidden}] do
        {:ok, patched} = HTMLRenderer.apply_ops(render!(old), Diff.diff(old, new))
        assert HTMLRenderer.html(patched) == html!(new)
      end
    end

    test "render/2 and TestRenderer.render/2 see the same resolved :error props" do
      {:ok, test_state} = TestRenderer.render(signup(@invalid), defs: Widgets.core())
      {:ok, email} = TestRenderer.find(test_state, "email")
      assert email.props.error == "can't be blank"
      assert html!(signup(@invalid)) =~ ~s(id="email-error">can&#39;t be blank</p>)
    end

    test "the moduledoc documents the form contract" do
      {:docs_v1, _, _, _, %{"en" => moduledoc}, _, _} = Code.fetch_docs(HTMLRenderer)

      for name <-
            ~w(lvn-form lvn-form__error lvn-form__summary lvn-form__summary-list
               lvn-form__summary-link lvn-form__submit aria-invalid aria-describedby
               aria-disabled lvn_value_name :form_without_on_submit :nested_form
               :field_submit_in_form :invalid_changeset docs/adr/R-028.md) ++
              ["| `Form` |"] do
        assert moduledoc =~ name, name
      end
    end
  end

  # The bound Checkbox inside a Form: its R-026 click push, no own form
  # wrapper and no name, so it adds nothing to the form's fields.
  defp checkbox_html do
    ~s(<label class="lvn-checkbox"><input id="terms" class="lvn-checkbox__input" type="checkbox" ) <>
      ~s(phx-click="[[&quot;push&quot;,{&quot;event&quot;:&quot;terms&quot;,&quot;value&quot;:) <>
      ~s({&quot;lvn_event&quot;:&quot;on_change&quot;,&quot;lvn_widget&quot;:&quot;terms&quot;,) <>
      ~s(&quot;value&quot;:&quot;true&quot;}}]]">Terms</label>)
  end
end

defmodule LiveViewNative.UI.HTMLRendererInputWiringTest do
  # The rendered wiring of the input widgets (docs/adr/R-026.md, D2),
  # driven on the rendered elements through Phoenix.LiveViewTest, not with
  # render_hook/3, so the Web markup itself is proven. Not async: it runs a
  # LiveView under the shared test endpoint.
  use ExUnit.Case, async: false
  use LiveViewNative.UI.Test

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias LiveViewNative.UI.{Event, HTMLRenderer, Widget}
  alias LiveViewNativeTest.UI.InputsAppLive

  @endpoint LiveViewNativeTest.Endpoint

  setup do
    conn =
      build_conn()
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.put_req_header("accept", "text/html")

    {:ok, view, _html} = live_isolated(conn, InputsAppLive)
    send(view.pid, {:observe, self()})
    _ = render(view)
    {:ok, view: view}
  end

  defp next_event do
    assert_receive {:lvn_event, handler, %Event{} = event}
    {handler, event}
  end

  test "phx-change on the text input delivers the same %Event{} as enter_text/3", %{view: view} do
    view |> element("#name") |> render_change(%{"value" => "Ann"})
    wired = next_event()

    send(view.pid, {:set, :name, ""})
    enter_text(view, "name", "Ann")
    assert next_event() == wired

    assert wired ==
             {"set_name",
              %Event{event: :on_change, widget_id: "name", widget_type: "TextField", value: "Ann"}}
  end

  test "phx-submit on the field's form delivers the same %Event{} as submit_text/2", %{view: view} do
    send(view.pid, {:set, :name, "Ann"})
    _ = render(view)

    view |> element("form.lvn-text-field__form:has(#name)") |> render_submit()
    wired = next_event()

    submit_text(view, "name")
    assert next_event() == wired

    assert wired ==
             {"save_name",
              %Event{event: :on_submit, widget_id: "name", widget_type: "TextField", value: "Ann"}}
  end

  test "phx-click on each toggle delivers the same %Event{} as toggle/2", %{view: view} do
    for {id, key, reset} <- [
          {"terms", :terms, false},
          {"notify", :notify, false},
          {"size-m", :size, nil}
        ] do
      view |> element("##{id}") |> render_click()
      wired = next_event()

      send(view.pid, {:set, key, reset})
      toggle(view, id)
      assert next_event() == wired, id
    end
  end

  test "an obscured field's text goes through the same wiring", %{view: view} do
    view |> element("#secret") |> render_change(%{"value" => "pw"})

    assert next_event() ==
             {"set_secret",
              %Event{
                event: :on_change,
                widget_id: "secret",
                widget_type: "TextField",
                value: "pw"
              }}

    assert [{"input", attrs, _}] =
             view |> render() |> Floki.parse_fragment!() |> Floki.find("#secret")

    assert {"type", "password"} in attrs
  end

  test "rendering each input with a bound event never reaches Map.fetch!/2 without an entry" do
    for widget <- [
          Widget.new("TextField", id: "a", label: "A", events: [on_change: "c"]),
          Widget.new("TextField", id: "a", label: "A", events: [on_submit: "s"]),
          Widget.new("Checkbox", id: "a", label: "A", events: [on_change: "c"]),
          Widget.new("Switch", id: "a", label: "A", events: [on_change: "c"]),
          Widget.new("Radio",
            id: "a",
            label: "A",
            group: "g",
            value: "v",
            events: [on_change: "c"]
          )
        ] do
      assert {:ok, _html} = HTMLRenderer.render_to_string(widget), widget.type
    end
  end

  test "checked and disabled use native attributes, never aria-checked or aria-disabled",
       %{view: view} do
    send(view.pid, {:set, :terms, true})
    send(view.pid, {:disable, "notify"})
    html = render(view)

    doc = Floki.parse_fragment!(html)
    assert [{"input", terms, _}] = Floki.find(doc, "#terms")
    assert List.keymember?(terms, "checked", 0)
    assert [{"input", notify, _}] = Floki.find(doc, "#notify")
    assert List.keymember?(notify, "disabled", 0)

    refute html =~ "aria-checked"
    refute html =~ "aria-disabled"
  end
end

defmodule LiveViewNative.UI.HTMLRendererChoiceWiringTest do
  # The rendered wiring of the choice inputs (docs/adr/R-027.md, D3),
  # driven on the rendered elements through Phoenix.LiveViewTest. Not
  # async: it runs a LiveView under the shared test endpoint.
  use ExUnit.Case, async: false
  use LiveViewNative.UI.Test

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias LiveViewNative.UI.{Event, HTMLRenderer, Widget}
  alias LiveViewNativeTest.UI.ChoiceInputsAppLive

  @endpoint LiveViewNativeTest.Endpoint

  setup do
    conn =
      build_conn()
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.put_req_header("accept", "text/html")

    {:ok, view, _html} = live_isolated(conn, ChoiceInputsAppLive)
    send(view.pid, {:observe, self()})
    _ = render(view)
    {:ok, view: view}
  end

  defp next_event do
    assert_receive {:lvn_event, handler, %Event{} = event}
    {handler, event}
  end

  test "phx-change on the range input delivers the same %Event{} as set_value/3", %{view: view} do
    view |> element("#volume") |> render_change(%{"value" => "70"})
    wired = next_event()

    send(view.pid, {:set, :volume, 40})
    set_value(view, "volume", 70)
    assert next_event() == wired

    assert wired ==
             {"volume",
              %Event{event: :on_change, widget_id: "volume", widget_type: "Slider", value: 70}}
  end

  test "phx-change on the select delivers the same %Event{} as set_value/3", %{view: view} do
    view |> element("#size") |> render_change(%{"value" => "l"})
    wired = next_event()

    send(view.pid, {:set, :size, nil})
    set_value(view, "size", "l")
    assert next_event() == wired

    assert wired ==
             {"size",
              %Event{event: :on_change, widget_id: "size", widget_type: "Dropdown", value: "l"}}
  end

  test "phx-change on the date input delivers the same %Event{} as enter_text/3", %{view: view} do
    view |> element("#start") |> render_change(%{"value" => "2027-01-15"})
    wired = next_event()

    send(view.pid, {:set, :start, "2026-12-30"})
    enter_text(view, "start", "2027-01-15")
    assert next_event() == wired

    assert wired ==
             {"start",
              %Event{
                event: :on_change,
                widget_id: "start",
                widget_type: "DatePicker",
                value: "2027-01-15"
              }}
  end

  test "rendering each choice input with a bound event never reaches Map.fetch!/2 without an entry" do
    for widget <- [
          Widget.new("Slider", id: "a", label: "A", events: [on_change: "c"]),
          Widget.new("Dropdown", [id: "a", label: "A", events: [on_change: "c"]], [
            Widget.new("DropdownItem", label: "B", value: "b")
          ]),
          Widget.new("DatePicker", id: "a", label: "A", events: [on_change: "c"])
        ] do
      assert {:ok, html} = HTMLRenderer.render_to_string(widget), widget.type
      assert html =~ "phx-change=", widget.type
    end
  end

  test "render_to_string/1 gives the documented markup for a bound slider" do
    assert {:ok, html} =
             HTMLRenderer.render_to_string(
               Widget.new("Slider",
                 id: "vol",
                 label: "Volume",
                 value: 40,
                 value_text: "40 %",
                 events: [on_change: "vol"]
               )
             )

    push =
      ~s([["push",{"event":"vol","value":{"lvn_event":"on_change","lvn_widget":"vol"}}]])
      |> Phoenix.HTML.html_escape()
      |> Phoenix.HTML.safe_to_string()

    assert html ==
             ~s(<form class="lvn-slider__form" phx-submit="[]"><label class="lvn-slider">) <>
               ~s(<span class="lvn-slider__label">Volume</span><input id="vol" class="lvn-slider__input" ) <>
               ~s(type="range" name="value" min="0" max="100" step="1" value="40" aria-valuetext="40 %" ) <>
               ~s(phx-change="#{push}"><span class="lvn-slider__value" aria-hidden="true">40 %</span>) <>
               ~s(</label></form>)
  end

  test "the HTMLRenderer moduledoc maps the new widgets and lists their classes" do
    {:docs_v1, _, _, _, %{"en" => moduledoc}, _, _} = Code.fetch_docs(HTMLRenderer)

    for widget <- ~w(Slider Dropdown DropdownItem DatePicker) do
      assert moduledoc =~ "| `#{widget}` |", widget
    end

    for class <- ~w(lvn-slider lvn-slider__form lvn-slider__label lvn-slider__input
                    lvn-slider__value lvn-dropdown lvn-dropdown__form lvn-dropdown__label
                    lvn-dropdown__select lvn-date-picker lvn-date-picker__form
                    lvn-date-picker__label lvn-date-picker__input) do
      assert moduledoc =~ "`#{class}`", class
    end

    for reason <- ~w(invalid_range invalid_date invalid_dropdown_child empty_dropdown
                     duplicate_item_value unknown_value not_in_dropdown) do
      assert moduledoc =~ ":#{reason}", reason
    end

    assert moduledoc =~ "`aria-valuetext`"
    assert moduledoc =~ "eight exceptions"
  end
end

defmodule LiveViewNative.UI.HTMLRendererThemeTest do
  # Themes (docs/adr/R-029.md, D3): the theme: option, theme_attrs/1 and
  # spacing tokens.
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.{Diff, HTMLRenderer, Snapshot, Theme, Widget, WidgetTreeGen}

  defp counter_tree do
    Widget.new("Column", [spacing: 16], [
      Widget.new("Text", [id: "count", font_size: 24], ["Count: 0"]),
      Widget.new("Row", [spacing: 8], [
        Widget.new("Button", id: "dec", label: "-1", variant: :outlined),
        Widget.new("Button", id: "inc", label: "+1")
      ])
    ])
  end

  defp html!(tree) do
    {:ok, state} = HTMLRenderer.render(tree, [])
    HTMLRenderer.html(state)
  end

  describe "themes (R-029)" do
    defp theme!(overrides) do
      {:ok, theme} = Theme.new(overrides)
      theme
    end

    test "rendering without theme: and with Theme.default() gives byte-identical HTML" do
      for tree <- [counter_tree() | WidgetTreeGen.core_trees(29, 60)] do
        {:ok, plain} = HTMLRenderer.render(tree, [])
        {:ok, themed} = HTMLRenderer.render(tree, theme: Theme.default())
        assert HTMLRenderer.html(themed) == HTMLRenderer.html(plain)
        assert themed.theme == Theme.default()
      end

      for {name, _html} <- Snapshot.all(), not String.starts_with?(name, "theme_") do
        refute File.read!(Snapshot.path(name)) =~ "lvn-theme", name
      end
    end

    test "theme_attrs/1: nothing for the default, style and brightness otherwise" do
      assert HTMLRenderer.theme_attrs(Theme.default()) == []

      assert HTMLRenderer.theme_attrs(theme!(brightness: :dark, spacing: %{m: 20})) == [
               style: "--lvn-space-m:1.25rem",
               "data-lvn-brightness": "dark"
             ]

      assert HTMLRenderer.theme_attrs(theme!(brightness: :light)) == [
               "data-lvn-brightness": "light"
             ]

      assert HTMLRenderer.theme_attrs(theme!(colors: %{light: %{primary: "#00507a"}})) == [
               style: "--lvn-light-color-primary:#00507a"
             ]
    end

    test "theme_attrs/1 writes every token in the documented order (1.4.4, 1.4.10)" do
      theme =
        theme!(
          spacing: %{xs: 2, s: 6, m: 12, l: 20, xl: 40},
          typography: %{
            font_family: "Inter, sans-serif",
            monospace_family: "Fira Code",
            display: %{size: 40, line_height: 1.1},
            caption: %{size: 13, line_height: 2}
          },
          colors: %{
            dark: %{on_primary: "#000000"},
            light: %{on_primary: "#fefefe", text: "#000000"}
          }
        )

      [style: style] = HTMLRenderer.theme_attrs(theme)

      assert String.split(style, ";") == [
               "--lvn-light-color-text:#000000",
               "--lvn-light-color-on-primary:#fefefe",
               "--lvn-dark-color-on-primary:#000000",
               "--lvn-font-family:Inter, sans-serif",
               "--lvn-font-family-mono:Fira Code",
               "--lvn-text-display-size:2.5rem",
               "--lvn-text-display-line-height:1.1",
               "--lvn-text-caption-size:0.8125rem",
               "--lvn-text-caption-line-height:2",
               "--lvn-space-xs:0.125rem",
               "--lvn-space-s:0.375rem",
               "--lvn-space-m:0.75rem",
               "--lvn-space-l:1.25rem",
               "--lvn-space-xl:2.5rem"
             ]

      for declaration <- String.split(style, ";"),
          declaration =~ ~r/-(size|space-[a-z]+):/ do
        assert declaration =~ ~r/:[\d.]+rem$/, declaration
      end

      for declaration <- String.split(style, ";"), declaration =~ ~r/line-height:/ do
        assert declaration =~ ~r/:[\d.]+$/, declaration
      end
    end

    test "theme_attrs/1 raises for a value that is not a valid theme" do
      assert_raise ArgumentError, ~r/theme_attrs\/1 expects a valid/, fn ->
        HTMLRenderer.theme_attrs(:dark)
      end
    end

    test "render/2 and render_list_item/3 raise ArgumentError for a theme that is not a valid struct" do
      tree = Widget.new("Column")
      broken = put_in(Theme.default().colors.light.text, "#ffffff")

      for bad <- [:dark, %{brightness: :dark}, %Theme{spacing: %{}}, broken] do
        assert_raise ArgumentError, ~r/:keymap and :environment and :theme/, fn ->
          HTMLRenderer.render(tree, theme: bad)
        end
      end

      list = Widget.new("ListView", id: "l", label: "L", stream: "s")

      assert_raise ArgumentError, ~r/render_list_item\/3 takes no options/, fn ->
        HTMLRenderer.render_list_item(list, Widget.new("Text", [id: "i"], ["x"]), theme: :dark)
      end

      assert_raise ArgumentError, fn ->
        HTMLRenderer.render(tree, theme: Theme.default(), theme: Theme.default())
      end
    end

    test "apply_ops/2 output equals a fresh render/2 of the new tree with the same theme (contract (a))" do
      {:ok, app} = Theme.new(colors: %{light: %{background: "#dddddd"}}, brightness: :dark)
      inner = fn text -> Widget.new("Theme", [], [Widget.new("Text", [id: "t"], [text])]) end
      old = Widget.new("Column", [], [inner.("a")])
      new = Widget.new("Column", [], [inner.("b"), Widget.new("Theme", [brightness: :light], [])])

      {:ok, state} = HTMLRenderer.render(old, theme: app)
      {:ok, fresh} = HTMLRenderer.render(new, theme: app)
      {:ok, patched} = HTMLRenderer.apply_ops(state, Diff.diff(old, new))

      assert HTMLRenderer.html(patched) == HTMLRenderer.html(fresh)
      assert patched.theme == app
      assert HTMLRenderer.html(patched) =~ ~s(<div class="lvn-theme" data-lvn-brightness="dark">)

      # A change the state's theme rejects is an invalid tree.
      bad =
        Widget.new("Column", [], [
          Widget.new("Theme", [overrides: %{colors: %{light: %{text: "#6b6b6b"}}}], [])
        ])

      assert {:ok, _state} = HTMLRenderer.render(bad, [])

      assert {:error, %{reason: :invalid_tree, errors: [%{reason: :insufficient_contrast} | _]}} =
               HTMLRenderer.apply_ops(state, Diff.diff(old, bad))
    end

    test "render_list_item/3 checks a Theme in the item against the theme: option" do
      list = Widget.new("ListView", id: "l", label: "L", stream: "s")

      item =
        Widget.new("Theme", [id: "i", overrides: %{colors: %{light: %{text: "#6b6b6b"}}}], [
          Widget.new("Text", [], ["x"])
        ])

      assert {:ok, html} = HTMLRenderer.render_list_item(list, item, [])

      assert IO.iodata_to_binary(html) ==
               ~s(<div class="lvn-theme" style="--lvn-light-color-text:#6b6b6b">) <>
                 ~s(<span class="lvn-text">x</span></div>)

      {:ok, grey} = Theme.new(colors: %{light: %{background: "#dddddd"}}, brightness: :dark)

      assert {:error, [%{path: [], reason: :insufficient_contrast}]} =
               HTMLRenderer.render_list_item(list, item, theme: grey)

      {:ok, dark} = Theme.new(brightness: :dark)
      {:ok, html} = HTMLRenderer.render_list_item(list, %{item | props: %{}}, theme: dark)
      assert IO.iodata_to_binary(html) =~ ~s(<div class="lvn-theme" data-lvn-brightness="dark">)
    end

    test "Column and Row spacing and Padding padding take a spacing token" do
      for type <- ~w(Column Row) do
        html = html!(Widget.new(type, spacing: :m))
        assert html =~ ~s|style="--lvn-spacing:var(--lvn-space-m)"|, type
      end

      assert html!(Widget.new("Column", spacing: 16)) =~ ~s(style="--lvn-spacing:1rem")

      assert html!(Widget.new("Padding", padding: :s, padding_x: 4, padding_y: :xl)) ==
               ~s|<div class="lvn-padding" style="--lvn-padding:var(--lvn-space-s);| <>
                 ~s|--lvn-padding-x:0.25rem;--lvn-padding-y:var(--lvn-space-xl)"></div>|
    end

    test "an unknown spacing token is :invalid_prop_value; a negative padding is still :out_of_range" do
      for widget <- [
            Widget.new("Column", spacing: :huge),
            Widget.new("Row", spacing: "m"),
            Widget.new("Padding", padding: :big)
          ] do
        assert {:error, [%{reason: :invalid_prop_value, message: message}]} =
                 HTMLRenderer.render(widget, [])

        assert message =~ "be of type :"
        assert message =~ "or be one of [:xs, :s, :m, :l, :xl]"
      end

      assert {:error, [%{reason: :out_of_range, prop: :padding}]} =
               HTMLRenderer.render(Widget.new("Padding", padding: -1), [])
    end

    test "the moduledoc maps Theme, lists lvn-theme, the new properties and the error order" do
      {:docs_v1, _, _, _, %{"en" => moduledoc}, _, _} = Code.fetch_docs(HTMLRenderer)

      assert moduledoc =~ "| `Theme` |"
      assert moduledoc =~ "`lvn-theme`"

      for property <- ~w(--lvn-light-color- --lvn-dark-color- --lvn-font-family
                         --lvn-font-family-mono --lvn-space-) do
        assert moduledoc =~ property, property
      end

      assert moduledoc =~ "`data-lvn-input`, `data-lvn-brightness`"
      assert moduledoc =~ ":invalid_theme_override"
      assert moduledoc =~ ":insufficient_contrast"
      refute moduledoc =~ "Dark\n      mode and themes: R-029."
      refute moduledoc =~ "themes: R-029."
    end
  end
end
