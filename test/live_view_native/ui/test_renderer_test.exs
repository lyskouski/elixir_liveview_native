defmodule LiveViewNative.UI.TestRendererTest do
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.{Diff, TestRenderer, TestWidgets, Widget, WidgetDef}

  doctest LiveViewNative.UI.TestRenderer

  defp w(type, attrs \\ [], children \\ []), do: Widget.new(type, attrs, children)

  defp render!(tree, opts \\ []) do
    {:ok, state} = TestRenderer.render(tree, opts)
    state
  end

  defp focused!(tree, id, opts \\ []) do
    {:ok, state} = tree |> render!(opts) |> TestRenderer.focus(id)
    state
  end

  defp kinds(ops), do: ops |> Enum.map(&elem(&1, 0)) |> Enum.uniq()

  defp defs, do: [defs: TestWidgets.all()]

  defp list(ids, child_fun \\ fn id -> [id] end) do
    w("Column", [id: "list"], Enum.map(ids, &w("Item", [id: &1, label: &1], child_fun.(&1))))
  end

  defp entry(entries, path), do: Enum.find(entries, &(&1.path == path))

  describe "render/2" do
    test "returns a state holding the tree and a render log" do
      tree = w("Column", [id: "root"], [w("Text", [], ["Hi"])])
      assert {:ok, state} = TestRenderer.render(tree, [])
      assert TestRenderer.tree(state) == tree
      assert TestRenderer.log(state) == [{:render, tree}]
      assert TestRenderer.focused(state) == nil
    end

    test "returns the Widget.validate/1 errors for a structurally invalid tree" do
      tree = w("Column", [], [w("Text", id: "a"), w("Text", id: "a")])
      assert {:error, [_ | _]} = expected = Widget.validate(tree)
      assert TestRenderer.render(tree, []) == expected
    end

    test "with defs, returns the WidgetDef.validate_tree/2 errors for an unknown prop" do
      tree = w("Column", [], [w("Button", label: "Save", foo: 1)])
      assert {:error, [_ | _]} = expected = WidgetDef.validate_tree(tree, TestWidgets.all())
      assert TestRenderer.render(tree, defs()) == expected
    end

    test "with defs, rejects a type no definition covers" do
      assert {:error, [%{reason: :unknown_widget_type}]} =
               TestRenderer.render(w("Item"), defs())
    end

    test "with defs, keeps the tree as given, without filling defaults" do
      tree = w("Column", [], [w("Button", label: "Save")])
      state = render!(tree, defs())
      assert TestRenderer.tree(state) == tree
      refute Map.has_key?(hd(TestRenderer.tree(state).children).props, :disabled)
    end

    test "raises ArgumentError for an unknown option" do
      assert_raise ArgumentError, ~r/:foo/, fn -> TestRenderer.render(w("Column"), foo: 1) end

      assert_raise ArgumentError, ~r/:other/, fn ->
        TestRenderer.render(w("Column"), defs: [], other: 1)
      end
    end

    test "raises ArgumentError when opts is not a keyword list" do
      assert_raise ArgumentError, fn -> TestRenderer.render(w("Column"), :bad) end
      assert_raise ArgumentError, fn -> TestRenderer.render(w("Column"), [:defs]) end
    end

    test "raises ArgumentError when :defs is not a list of widget definitions" do
      assert_raise ArgumentError, fn -> TestRenderer.render(w("Column"), defs: :x) end
      assert_raise ArgumentError, fn -> TestRenderer.render(w("Column"), defs: nil) end
      assert_raise ArgumentError, fn -> TestRenderer.render(w("Column"), defs: [String]) end
    end

    test "returns the validator's error, without raising, for a tree that is not a widget" do
      for tree <- [nil, "text", %{}] do
        assert {:error, [_ | _]} = TestRenderer.render(tree, [])
        assert TestRenderer.render(tree, []) == Widget.validate(tree)

        assert TestRenderer.render(tree, defs()) ==
                 WidgetDef.validate_tree(tree, TestWidgets.all())
      end
    end
  end

  describe "apply_ops/2" do
    test "stores the patched tree and appends {:apply_ops, ops} to the log" do
      old = w("Column", [], [w("Text", [], ["Hi"])])
      new = w("Column", [], [w("Text", [], ["Hello"]), w("Text", [], ["there"])])
      ops = Diff.diff(old, new)

      assert {:ok, state} = old |> render!() |> TestRenderer.apply_ops(ops)
      assert TestRenderer.tree(state) == new
      assert TestRenderer.log(state) == [{:render, old}, {:apply_ops, ops}]
    end

    test "an empty op list keeps an equal tree and still logs {:apply_ops, []}" do
      tree = w("Column", [], ["a"])
      assert {:ok, state} = tree |> render!() |> TestRenderer.apply_ops([])
      assert TestRenderer.tree(state) == tree
      assert List.last(TestRenderer.log(state)) == {:apply_ops, []}
    end

    test "returns the Diff.patch/2 error unchanged and leaves the state usable" do
      tree = w("Column", [], ["a"])
      state = render!(tree)

      assert {:error, error} = TestRenderer.apply_ops(state, [{:remove, [9]}])
      assert {:error, error} == Diff.patch(tree, [{:remove, [9]}])
      assert %{index: 0, reason: :index_out_of_range, op: {:remove, [9]}} = error

      assert TestRenderer.tree(state) == tree
      assert TestRenderer.log(state) == [{:render, tree}]
      assert {:ok, _state} = TestRenderer.apply_ops(state, [])
    end

    test "rejects ops that leave two nodes with the same id" do
      state = render!(w("Column", [], [w("Text", id: "a")]))

      assert {:error, error} = TestRenderer.apply_ops(state, [{:insert, [1], w("Row", id: "a")}])

      assert %{op: nil, index: nil, reason: :invalid_tree, errors: [first | _]} = error
      assert first.reason == :duplicate_id
      assert error.message =~ "invalid tree"
      assert error.message =~ first.message
    end

    test "accepts a keyed node inserted in its new parent before it leaves the old one" do
      old = w("Column", [], [w("Row", [id: "r1"], [w("Text", id: "x")]), w("Row", id: "r2")])
      new = w("Column", [], [w("Row", id: "r1"), w("Row", [id: "r2"], [w("Text", id: "x")])])
      ops = [{:insert, [1, 0], w("Text", id: "x")}, {:remove, [0, 0]}]

      assert {:ok, state} = old |> render!() |> TestRenderer.apply_ops(ops)
      assert TestRenderer.tree(state) == new
    end

    test "with defs, rejects ops that set an undeclared prop" do
      state = render!(w("Column", [], [w("Button", label: "Save")]), defs())
      ops = [{:update, [0], %{props: %{set: %{bogus: 1}, unset: []}}}]

      assert {:error, %{reason: :invalid_tree, errors: [%{reason: :unknown_prop}]}} =
               TestRenderer.apply_ops(state, ops)
    end
  end

  describe "apply_ops/2 never raises" do
    test "for bad ops values" do
      bad = [
        nil,
        :x,
        "ops",
        %{},
        [:x],
        [{:insert}],
        [{:remove, [-1]}],
        [{:update, [], %{}}],
        [{:move, [], 0}],
        [{:remove, []}],
        [{:remove, [0]} | :tail]
      ]

      state = render!(w("Column", [id: "c"], [w("Text", id: "t")]))
      {:ok, focused} = TestRenderer.focus(state, "t")

      for ops <- bad, s <- [state, focused] do
        assert {:error, %{reason: _}} = TestRenderer.apply_ops(s, ops), inspect(ops)
      end
    end

    test "for an inserted widget that is malformed, with and without focus and defs" do
      malformed = [
        %Widget{type: "Text", children: :x},
        %Widget{type: "Text", children: [:atom]},
        %Widget{type: 1},
        %Widget{type: "Button", props: :x}
      ]

      for opts <- [[], defs()], child <- malformed do
        state = render!(w("Column", [id: "c"], [w("Text", id: "t")]), opts)
        {:ok, focused} = TestRenderer.focus(state, "t")

        for s <- [state, focused] do
          # Diff.patch/2 rejects some malformed children itself
          # (:invalid_child); the rest fail the final-tree validation.
          assert {:error, %{reason: reason}} =
                   TestRenderer.apply_ops(s, [{:insert, [1], child}]),
                 inspect({opts, child})

          assert reason in [:invalid_child, :invalid_tree],
                 inspect({opts, child})
        end
      end
    end
  end

  describe "find/2 and text/1" do
    test "find/2 returns the widget with the id, or :error" do
      x = w("Text", [id: "x"], ["deep"])
      state = render!(w("Column", [id: "root"], [w("Row", [], ["a", x])]))

      assert TestRenderer.find(state, "x") == {:ok, x}
      assert {:ok, %Widget{type: "Column"}} = TestRenderer.find(state, "root")
      assert TestRenderer.find(state, "missing") == :error
      assert TestRenderer.find(state, nil) == :error
    end

    test "text/1 joins the text nodes in pre-order with spaces" do
      tree =
        w("Column", [], [
          "a",
          w("Row", [], ["b", w("Text", [], ["c"]), "d"]),
          w("Divider"),
          "e"
        ])

      assert tree |> render!() |> TestRenderer.text() == "a b c d e"
      assert w("Column") |> render!() |> TestRenderer.text() == ""
    end
  end

  describe "accessibility/1" do
    setup do
      tree =
        w("Column", [id: "root"], [
          w("Button", id: "save", label: "Save"),
          w("Text", [], ["Hello", "world"]),
          w("Divider"),
          w("Bag", [], [w("Button", [id: "inner", label: "Hidden"], []), "secret"]),
          w("Row", [], [w("Text", [], ["Exposed"])])
        ])

      %{tree: tree, state: render!(tree, defs())}
    end

    test "4.1.2, 1.3.1: a button exposes role, name and state with the declared default",
         %{state: state} do
      assert %{
               path: [0],
               id: "save",
               type: "Button",
               role: :button,
               name: "Save",
               value: nil,
               state: %{disabled: false},
               hidden: false
             } = state |> TestRenderer.accessibility() |> entry([0])
    end

    test "1.3.1: a Text takes its name from its text children", %{state: state} do
      assert %{role: :text, name: "Hello world", hidden: false} =
               state |> TestRenderer.accessibility() |> entry([1])
    end

    test "1.3.1: a :children name uses only direct text children, nil when there are none" do
      tree = w("Column", [], [w("Text", [], ["a", w("Text", [], ["inner"]), "b"]), w("Text")])
      entries = tree |> render!(defs()) |> TestRenderer.accessibility()

      assert entry(entries, [0]).name == "a b"
      assert entry(entries, [0, 1]).name == "inner"
      assert entry(entries, [1]).name == nil
    end

    test "1.3.1: a generic container is exposed and keeps its children exposed",
         %{state: state} do
      entries = TestRenderer.accessibility(state)
      assert %{role: :generic, hidden: false, name: nil} = entry(entries, [])
      assert %{role: :generic, hidden: false} = entry(entries, [4])
      assert %{role: :text, name: "Exposed", hidden: false} = entry(entries, [4, 0])
    end

    test "1.1.1: a decorative widget is hidden and exposes nothing", %{state: state} do
      assert %{type: "Divider", hidden: true, role: nil, name: nil, value: nil, state: %{}} =
               state |> TestRenderer.accessibility() |> entry([2])
    end

    test "1.1.1: a widget nested under a decorative widget is hidden", %{state: state} do
      entries = TestRenderer.accessibility(state)
      assert %{type: "Bag", hidden: true} = entry(entries, [3])

      assert %{id: "inner", hidden: true, role: nil, name: nil, value: nil, state: %{}} =
               entry(entries, [3, 0])
    end

    test "entries are in pre-order, with paths, and skip text nodes", %{state: state} do
      assert Enum.map(TestRenderer.accessibility(state), & &1.path) ==
               [[], [0], [1], [2], [3], [3, 0], [4], [4, 0]]
    end

    test "a nil prop counts as absent and falls back to the default" do
      entries =
        w("Button", label: "Go", disabled: nil) |> render!(defs()) |> TestRenderer.accessibility()

      assert [%{state: %{disabled: false}}] = entries
    end

    test "4.1.2: a state change through :update shows in the snapshot", %{state: state} do
      ops = [{:update, [0], %{props: %{set: %{disabled: true}, unset: []}}}]
      assert {:ok, state} = TestRenderer.apply_ops(state, ops)

      assert %{role: :button, name: "Save", state: %{disabled: true}} =
               state |> TestRenderer.accessibility() |> entry([0])
    end

    test "4.1.2: a name change through Diff.diff/2 shows in the snapshot", %{tree: tree} do
      [button | rest] = tree.children
      new = %{tree | children: [%{button | props: %{label: "Saved"}} | rest]}
      state = render!(tree, defs())

      assert {:ok, state} = TestRenderer.apply_ops(state, Diff.diff(tree, new))
      assert %{name: "Saved"} = state |> TestRenderer.accessibility() |> entry([0])
    end

    test "raises ArgumentError without defs, telling the caller to pass defs:" do
      state = render!(w("Column"))

      error = assert_raise ArgumentError, fn -> TestRenderer.accessibility(state) end
      assert error.message =~ "defs:"
    end
  end

  describe "focus" do
    test "focus/2 sets the focused id and is not logged" do
      state = render!(list(["a", "b"]))
      assert TestRenderer.focused(state) == nil
      assert {:ok, focused} = TestRenderer.focus(state, "b")
      assert TestRenderer.focused(focused) == "b"
      assert TestRenderer.log(focused) == TestRenderer.log(state)
    end

    test "2.4.3: ops that only :move the keyed node keep focus" do
      old = list(["a", "b", "c"])
      new = list(["b", "c", "a"])
      ops = Diff.diff(old, new)
      assert kinds(ops) == [:move]

      assert {:ok, s} = old |> focused!("b") |> TestRenderer.apply_ops(ops)
      assert TestRenderer.focused(s) == "b"
      assert List.last(TestRenderer.log(s)) == {:apply_ops, ops}
    end

    test "2.4.3: ops that only :update the keyed node keep focus" do
      old = list(["a", "b"])
      new = list(["a", "b"], fn id -> [id <> "!"] end)

      new = %{
        new
        | children: Enum.map(new.children, &%{&1 | props: Map.put(&1.props, :size, 2)})
      }

      ops = Diff.diff(old, new)
      assert kinds(ops) == [:update]
      assert Enum.any?(ops, &match?({:update, [1], _}, &1))

      assert {:ok, s} = old |> focused!("b") |> TestRenderer.apply_ops(ops)
      assert TestRenderer.focused(s) == "b"
    end

    test "2.4.3: ops that :move and :update the keyed node keep focus" do
      old = list(["a", "b", "c"])
      new = list(["b", "a", "c"], fn id -> [id <> "?"] end)
      ops = Diff.diff(old, new)
      assert Enum.sort(kinds(ops)) == [:move, :update]

      assert {:ok, s} = old |> focused!("b") |> TestRenderer.apply_ops(ops)
      assert TestRenderer.focused(s) == "b"
    end

    test "2.4.3: removing the focused node loses focus and logs it" do
      old = list(["a", "b", "c"])
      new = list(["a", "c"])
      ops = Diff.diff(old, new)

      assert {:ok, s} = old |> focused!("b") |> TestRenderer.apply_ops(ops)
      assert TestRenderer.focused(s) == nil
      assert Enum.take(TestRenderer.log(s), -2) == [{:apply_ops, ops}, {:focus_lost, "b"}]
    end

    test "2.4.3: removing an ancestor of the focused node loses focus" do
      old = w("Column", [id: "root"], [w("Row", [id: "r"], [w("Item", id: "b")])])
      new = w("Column", id: "root")

      assert {:ok, s} = old |> focused!("b") |> TestRenderer.apply_ops(Diff.diff(old, new))
      assert TestRenderer.focused(s) == nil
      assert List.last(TestRenderer.log(s)) == {:focus_lost, "b"}
    end

    test "2.4.3: a keyed node moved to another parent loses focus, though it still exists" do
      old = w("Column", [], [w("Row", [id: "r1"], [w("Item", id: "b")]), w("Row", id: "r2")])
      new = w("Column", [], [w("Row", id: "r1"), w("Row", [id: "r2"], [w("Item", id: "b")])])
      ops = Diff.diff(old, new)
      assert Enum.sort(kinds(ops)) == [:insert, :remove]

      assert {:ok, s} = old |> focused!("b") |> TestRenderer.apply_ops(ops)
      assert TestRenderer.focused(s) == nil
      assert {:ok, _} = TestRenderer.find(s, "b")
      assert List.last(TestRenderer.log(s)) == {:focus_lost, "b"}
    end

    test "2.4.3: inserting the new copy before removing the old one still loses focus" do
      old = w("Column", [], [w("Row", [id: "r1"], [w("Item", id: "b")]), w("Row", id: "r2")])
      ops = [{:insert, [1, 0], w("Item", id: "b")}, {:remove, [0, 0]}]

      assert {:ok, s} = old |> focused!("b") |> TestRenderer.apply_ops(ops)
      assert TestRenderer.focused(s) == nil
      assert {:ok, _} = TestRenderer.find(s, "b")
    end

    test "2.4.3: a root replacement loses focus" do
      old = w("Column", [id: "root"], [w("Item", id: "b")])
      new = w("Row", [id: "root"], [w("Item", id: "b")])
      ops = Diff.diff(old, new)
      assert [{:remove, []}, {:insert, [], ^new}] = ops

      assert {:ok, s} = old |> focused!("b") |> TestRenderer.apply_ops(ops)
      assert TestRenderer.focused(s) == nil
      assert TestRenderer.tree(s) == new
    end

    test "2.4.3: removing a sibling keeps focus and logs nothing extra" do
      old = list(["a", "b", "c"])
      new = list(["b", "c"])
      ops = Diff.diff(old, new)

      assert {:ok, s} = old |> focused!("b") |> TestRenderer.apply_ops(ops)
      assert TestRenderer.focused(s) == "b"
      assert List.last(TestRenderer.log(s)) == {:apply_ops, ops}
    end

    test "a failed apply_ops/2 keeps the caller's focus" do
      state = focused!(list(["a", "b"]), "b")
      assert {:error, _} = TestRenderer.apply_ops(state, [{:remove, [0, 7]}])
      assert TestRenderer.focused(state) == "b"
    end

    test "1.1.1, 2.1.1: focus/2 rejects unknown ids and decorative widgets" do
      tree =
        w("Column", [id: "root"], [
          w("Button", id: "save", label: "Save"),
          w("Divider", id: "line"),
          w("Bag", [id: "bag"], [w("Button", id: "inner", label: "Hidden")])
        ])

      state = render!(tree, defs())

      assert TestRenderer.focus(state, "missing") == {:error, :not_found}
      assert TestRenderer.focus(state, nil) == {:error, :not_found}
      assert TestRenderer.focus(state, 1) == {:error, :not_found}
      assert TestRenderer.focus(state, "line") == {:error, :not_focusable}
      assert TestRenderer.focus(state, "bag") == {:error, :not_focusable}
      assert TestRenderer.focus(state, "inner") == {:error, :not_focusable}
      assert {:ok, s} = TestRenderer.focus(state, "save")
      assert TestRenderer.focused(s) == "save"
    end

    test "without defs every existing id is focusable" do
      state = render!(w("Column", [], [w("Divider", id: "line")]))
      assert {:ok, s} = TestRenderer.focus(state, "line")
      assert TestRenderer.focused(s) == "line"
    end
  end
end
