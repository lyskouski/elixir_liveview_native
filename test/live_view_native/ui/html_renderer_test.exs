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
      # The R-061 hotkey snapshots carry aria-keyshortcuts on purpose; the
      # "hotkeys" describe block checks them.
      snapshots =
        Enum.reject(Snapshot.all(), fn {name, _html} ->
          String.starts_with?(name, "button_hotkey")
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
end
