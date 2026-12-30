defmodule LiveViewNative.UI.WidgetTest do
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.Widget

  doctest LiveViewNative.UI.Widget

  defp leaf(type \\ "Text"), do: %Widget{type: type}

  defp single_error(tree) do
    assert {:error, [error]} = Widget.validate(tree)
    error
  end

  defp summary(error), do: {error.path, error.field, error.reason}

  describe "struct" do
    test "has exactly the fields type, id, props, children and events" do
      assert %Widget{type: "X"} |> Map.keys() |> Enum.sort() ==
               [:__struct__, :children, :events, :id, :props, :type]
    end

    test "has the documented defaults" do
      widget = %Widget{type: "X"}

      assert widget.id == nil
      assert widget.props == %{}
      assert widget.children == []
      assert widget.events == %{}
    end

    test "requires :type" do
      assert_raise ArgumentError, ~r/:type/, fn ->
        Code.eval_string("%LiveViewNative.UI.Widget{}")
      end
    end
  end

  describe "new/3" do
    test "uses defaults when only type is given" do
      assert Widget.new("Text") ==
               %Widget{type: "Text", id: nil, props: %{}, children: [], events: %{}}
    end

    test "map and keyword attrs give the same widget" do
      from_map = Widget.new("Text", %{id: "t", size: 12, events: %{on_press: "go"}})
      from_keyword = Widget.new("Text", id: "t", size: 12, events: [on_press: "go"])

      assert from_map == from_keyword

      assert from_map == %Widget{
               type: "Text",
               id: "t",
               props: %{size: 12},
               events: %{on_press: "go"}
             }
    end

    test "takes :id and :events out of props" do
      widget = Widget.new("Input", id: "name", value: "x", events: %{on_change: "changed"})

      assert widget.id == "name"
      assert widget.events == %{on_change: "changed"}
      assert widget.props == %{value: "x"}
      refute Map.has_key?(widget.props, :id)
      refute Map.has_key?(widget.props, :events)
    end

    test "accepts an empty keyword list as attrs" do
      assert Widget.new("Text", [], ["a"]) == %Widget{type: "Text", children: ["a"]}
    end

    test "keeps children in order" do
      a = Widget.new("Text", [], ["a"])
      c = Widget.new("Text", [], ["c"])

      assert Widget.new("Column", [], [a, "b", c]).children == [a, "b", c]
    end

    test "keeps string keys in props for validate/1 to report" do
      assert Widget.new("Text", %{"size" => 1}).props == %{"size" => 1}
    end

    test "builds the Button from the acceptance criteria" do
      assert Widget.new("Button", [id: "save", label: "Save", events: [on_press: "save"]], []) ==
               %Widget{
                 type: "Button",
                 id: "save",
                 props: %{label: "Save"},
                 children: [],
                 events: %{on_press: "save"}
               }
    end

    test "raises ArgumentError when attrs is not a map or keyword list" do
      assert_raise ArgumentError, ~r/attrs/, fn -> Widget.new("Text", "x") end
      assert_raise ArgumentError, ~r/attrs/, fn -> Widget.new("Text", [1, 2]) end
    end

    test "raises ArgumentError when children is not a list" do
      assert_raise ArgumentError, ~r/children/, fn -> Widget.new("Text", [], :x) end
    end

    test "raises ArgumentError when :events is not a map or keyword list" do
      assert_raise ArgumentError, ~r/:events/, fn -> Widget.new("Text", events: "x") end
      assert_raise ArgumentError, ~r/:events/, fn -> Widget.new("Text", events: nil) end
      assert_raise ArgumentError, ~r/:events/, fn -> Widget.new("Text", events: [1]) end
    end
  end

  describe "validate/1 on valid trees" do
    test "accepts a single leaf" do
      tree = Widget.new("Text", [], ["Hello"])
      assert {:ok, ^tree} = Widget.validate(tree)
    end

    test "accepts a three-level tree with mixed text and widget children and unique ids" do
      tree =
        Widget.new("Column", [id: "root", spacing: 8], [
          "Intro",
          Widget.new("Row", [id: "row"], [
            Widget.new("Text", [id: "greeting"], ["Hello, ", "world"]),
            "between",
            Widget.new("Button", [id: "ok", label: "OK", events: [on_press: "ok"]], [])
          ]),
          ""
        ])

      assert {:ok, ^tree} = Widget.validate(tree)
    end

    test "accepts a tree with no ids" do
      tree = Widget.new("Column", [], [Widget.new("Text", [], ["a"]), Widget.new("Text")])
      assert {:ok, ^tree} = Widget.validate(tree)
    end

    test "accepts unique ids at different depths" do
      tree =
        Widget.new("Column", [id: "a"], [
          Widget.new("Row", [], [Widget.new("Text", id: "b"), Widget.new("Text", id: "c")]),
          Widget.new("Text", id: "d")
        ])

      assert {:ok, ^tree} = Widget.validate(tree)
    end

    test "accepts any atom as a prop key or event name" do
      tree = %Widget{type: "X", props: %{nil: 1, true: 2}, events: %{false: "f"}}
      assert {:ok, ^tree} = Widget.validate(tree)
    end
  end

  describe "validate/1 on invalid trees" do
    test ":invalid_type for \"\", nil and an atom" do
      for type <- ["", nil, :text] do
        assert summary(single_error(%Widget{type: type})) == {[], :type, :invalid_type}
      end
    end

    test ":invalid_id for \"\" and an integer" do
      for id <- ["", 123] do
        tree = %Widget{type: "Column", children: [leaf(), %Widget{type: "Text", id: id}]}
        assert summary(single_error(tree)) == {[1], :id, :invalid_id}
      end
    end

    test "an invalid id is not remembered, so it never also reports :duplicate_id" do
      tree = %Widget{type: "Column", id: "", children: [%Widget{type: "Text", id: ""}]}

      assert {:error, errors} = Widget.validate(tree)
      assert Enum.map(errors, &summary/1) == [{[], :id, :invalid_id}, {[0], :id, :invalid_id}]
    end

    test ":duplicate_id is reported at the second occurrence's path" do
      tree =
        Widget.new("Column", [], [
          Widget.new("Row", [], [Widget.new("Text", id: "same")]),
          Widget.new("Row", [], [leaf(), Widget.new("Text", id: "same")])
        ])

      assert summary(single_error(tree)) == {[1, 1], :id, :duplicate_id}
    end

    test ":duplicate_id between the root and a descendant" do
      tree = Widget.new("Column", [id: "x"], [Widget.new("Text", id: "x")])
      assert summary(single_error(tree)) == {[0], :id, :duplicate_id}
    end

    # Ids across the layouts of one Adaptive (docs/adr/R-093.md, D3).
    defp layouts(id, children) do
      Widget.new("Adaptive", [id: id], Enum.map(children, &Widget.new("AdaptiveLayout", [], &1)))
    end

    test "the same id in two layouts of one Adaptive is valid" do
      tree =
        layouts("main", [
          [Widget.new("Button", id: "save", label: "Save")],
          [Widget.new("Column", [], [Widget.new("Button", id: "save", label: "Save")])]
        ])

      assert Widget.validate(tree) == {:ok, tree}
    end

    test "the same id twice in one layout is :duplicate_id" do
      tree =
        layouts("main", [
          [
            Widget.new("Column", [], [
              Widget.new("Text", id: "save"),
              Widget.new("Text", id: "save")
            ])
          ],
          [Widget.new("Text", id: "save")]
        ])

      assert summary(single_error(tree)) == {[0, 0, 1], :id, :duplicate_id}
    end

    test "an id inside a layout and outside the Adaptive is :duplicate_id" do
      after_adaptive =
        Widget.new("Column", [], [
          layouts("main", [[Widget.new("Text", id: "x")], [Widget.new("Text", id: "x")]]),
          Widget.new("Text", id: "x")
        ])

      assert summary(single_error(after_adaptive)) == {[1], :id, :duplicate_id}

      before_adaptive =
        Widget.new("Column", [], [
          Widget.new("Text", id: "x"),
          layouts("main", [[Widget.new("Text", id: "x")], [Widget.new("Text", id: "y")]])
        ])

      assert summary(single_error(before_adaptive)) == {[1, 0, 0], :id, :duplicate_id}
    end

    test "the same id in two different Adaptives is :duplicate_id" do
      tree =
        Widget.new("Column", [], [
          layouts("one", [[Widget.new("Text", id: "x")]]),
          layouts("two", [[Widget.new("Text", id: "x")]])
        ])

      assert summary(single_error(tree)) == {[1, 0, 0], :id, :duplicate_id}
    end

    test "a layout child may not reuse the Adaptive's own id" do
      tree = layouts("main", [[Widget.new("Text", id: "main")]])
      assert summary(single_error(tree)) == {[0, 0], :id, :duplicate_id}
    end

    test ":invalid_props for a list" do
      assert summary(single_error(%Widget{type: "Text", props: [size: 1]})) ==
               {[], :props, :invalid_props}
    end

    test ":invalid_prop_key for a string key" do
      tree = %Widget{type: "Column", children: [%Widget{type: "Text", props: %{"size" => 1}}]}
      assert summary(single_error(tree)) == {[0], :props, :invalid_prop_key}
    end

    test ":reserved_prop_key for :id, :events and :children" do
      for key <- [:id, :events, :children] do
        tree = %Widget{type: "Text", props: %{key => "v"}}
        assert summary(single_error(tree)) == {[], :props, :reserved_prop_key}
      end
    end

    test ":invalid_children for a non-list" do
      for children <- [:x, "text", %{}] do
        assert summary(single_error(%Widget{type: "Column", children: children})) ==
                 {[], :children, :invalid_children}
      end
    end

    test ":invalid_child for an integer and a parser tuple, at the child's own path" do
      for bad <- [42, {"Text", [], []}] do
        tree = %Widget{
          type: "Column",
          children: [leaf(), %Widget{type: "Row", children: ["ok", bad]}]
        }

        assert summary(single_error(tree)) == {[1, 1], :children, :invalid_child}
      end
    end

    test ":invalid_children for an improper list, without raising" do
      tree = %Widget{type: "Column", children: [leaf() | :tail]}
      assert summary(single_error(tree)) == {[], :children, :invalid_children}
    end

    test ":invalid_child for a map tagged as a Widget but missing fields, without raising" do
      tree = %Widget{type: "Column", children: [%{__struct__: Widget, type: "Text"}]}
      assert summary(single_error(tree)) == {[0], :children, :invalid_child}
    end

    test ":invalid_events for a non-map" do
      for events <- ["x", [on_press: "go"]] do
        assert summary(single_error(%Widget{type: "Button", events: events})) ==
                 {[], :events, :invalid_events}
      end
    end

    test ":invalid_event_name for a string key" do
      tree = %Widget{type: "Button", events: %{"on_press" => "go"}}
      assert summary(single_error(tree)) == {[], :events, :invalid_event_name}
    end

    test ":invalid_event_handler for \"\" and a non-binary" do
      for handler <- ["", :go, nil, {"go", %{}}] do
        tree = %Widget{type: "Button", events: %{on_press: handler}}
        assert summary(single_error(tree)) == {[], :events, :invalid_event_handler}
      end
    end

    test "an event entry with a bad name and a bad handler reports both, name first" do
      assert {:error, errors} = Widget.validate(%Widget{type: "Button", events: %{"x" => 1}})

      assert Enum.map(errors, &summary/1) == [
               {[], :events, :invalid_event_name},
               {[], :events, :invalid_event_handler}
             ]
    end

    test ":not_a_widget for values that are not a %Widget{}" do
      for value <- [%{type: "Text"}, nil, {"Text", [], []}, "Text", %{__struct__: Widget}] do
        assert summary(single_error(value)) == {[], :type, :not_a_widget}
      end
    end

    test "returns every error in depth-first pre-order" do
      tree = %Widget{
        type: "",
        id: "dup",
        props: %{"bad" => 1},
        children: [
          %Widget{
            type: "Row",
            id: "",
            children: [leaf(), 7, %Widget{type: :oops, props: %{id: "x"}}]
          },
          %Widget{type: "Text", id: "dup", children: :nope},
          "text"
        ],
        events: %{on_press: ""}
      }

      assert {:error, errors} = Widget.validate(tree)

      assert Enum.map(errors, &summary/1) == [
               {[], :type, :invalid_type},
               {[], :props, :invalid_prop_key},
               {[], :events, :invalid_event_handler},
               {[0], :id, :invalid_id},
               {[0, 1], :children, :invalid_child},
               {[0, 2], :type, :invalid_type},
               {[0, 2], :props, :reserved_prop_key},
               {[1], :id, :duplicate_id},
               {[1], :children, :invalid_children}
             ]
    end

    test "every message is a non-empty binary containing the inspected offending value" do
      cases = [
        {%Widget{type: ""}, ""},
        {%Widget{type: nil}, nil},
        {%Widget{type: :text}, :text},
        {%Widget{type: "T", id: ""}, ""},
        {%Widget{type: "T", id: 123}, 123},
        {%Widget{type: "T", id: "a", children: [%Widget{type: "T", id: "a"}]}, "a"},
        {%Widget{type: "T", props: [size: 1]}, [size: 1]},
        {%Widget{type: "T", props: %{"size" => 1}}, "size"},
        {%Widget{type: "T", props: %{id: "v"}}, :id},
        {%Widget{type: "T", props: %{events: "v"}}, :events},
        {%Widget{type: "T", props: %{children: "v"}}, :children},
        {%Widget{type: "T", children: :x}, :x},
        {%Widget{type: "T", children: [42]}, 42},
        {%Widget{type: "T", children: [{"Text", [], []}]}, {"Text", [], []}},
        {%Widget{type: "T", events: "x"}, "x"},
        {%Widget{type: "T", events: %{"on_press" => "go"}}, "on_press"},
        {%Widget{type: "T", events: %{on_press: ""}}, ""},
        {%Widget{type: "T", events: %{on_press: :go}}, :go},
        {%{type: "Text"}, %{type: "Text"}},
        {nil, nil}
      ]

      for {tree, value} <- cases do
        assert {:error, [error]} = Widget.validate(tree)
        assert is_binary(error.message) and error.message != ""

        assert error.message =~ inspect(value),
               "expected #{inspect(error.message)} to contain #{inspect(value)}"

        assert error.message =~ inspect(error.path)
      end
    end

    test "messages name the path and the field" do
      tree = %Widget{type: "Column", children: [leaf(), %Widget{type: "Text", id: 123}]}

      assert single_error(tree).message ==
               "widget at path [1]: id must be nil or a non-empty string, got: 123"
    end
  end
end
