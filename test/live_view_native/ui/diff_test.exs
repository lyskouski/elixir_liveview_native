defmodule LiveViewNative.UI.DiffTest do
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.{Diff, Widget, WidgetTreeGen}

  doctest LiveViewNative.UI.Diff

  @seeds [11, 22, 33]

  defp w(type, attrs \\ [], children \\ []), do: Widget.new(type, attrs, children)

  defp kinds(ops), do: Enum.map(ops, &elem(&1, 0))

  defp round_trip!(old, new) do
    ops = Diff.diff(old, new)
    assert Diff.patch(old, ops) == {:ok, new}, "ops: #{inspect(ops)}"
    ops
  end

  defp three_level do
    w("Column", [id: "root", spacing: 4], [
      "Header",
      w("Row", [], [
        w("Text", [size: 12], ["Hello"]),
        "plain text",
        w("Button", [id: "save", label: "Save", events: [on_press: "save"]], [])
      ]),
      w("Text", [id: "footer"], ["Footer"])
    ])
  end

  defp keyed_list(ids, child_fun \\ fn _id -> [] end) do
    w("List", [id: "list"], Enum.map(ids, &w("Item", [id: &1, label: &1], child_fun.(&1))))
  end

  defp replay(seed, old, new) do
    """
    seed: #{seed}
    old: #{inspect(old, pretty: true, limit: :infinity)}
    new: #{inspect(new, pretty: true, limit: :infinity)}
    """
  end

  describe "no change" do
    test "a leaf gives no ops" do
      assert Diff.diff(w("Text"), w("Text")) == []
    end

    test "a three-level tree with mixed text and widget children gives no ops" do
      # Built twice, so the test does not depend on term sharing.
      assert Diff.diff(three_level(), three_level()) == []
    end

    test "a tree without ids gives no ops" do
      tree = w("Column", [], [w("Row", [], ["a", w("Text", [], ["b"])]), "c"])
      assert Diff.diff(tree, tree) == []
    end
  end

  describe "updates" do
    test "changing one prop gives exactly one update with set" do
      old = three_level()
      new = put_in_tree(old, [1, 0], &%{&1 | props: %{size: 14}})

      assert Diff.diff(old, new) == [{:update, [1, 0], %{props: %{set: %{size: 14}, unset: []}}}]
      round_trip!(old, new)
    end

    test "adding a prop puts it in set" do
      old = three_level()
      new = put_in_tree(old, [1, 0], &%{&1 | props: %{size: 12, bold: true}})

      assert Diff.diff(old, new) == [
               {:update, [1, 0], %{props: %{set: %{bold: true}, unset: []}}}
             ]
    end

    test "removing a prop puts it in unset" do
      old = three_level()
      new = put_in_tree(old, [1, 0], &%{&1 | props: %{}})

      assert Diff.diff(old, new) == [{:update, [1, 0], %{props: %{set: %{}, unset: [:size]}}}]
      round_trip!(old, new)
    end

    test "1 and 1.0 are different values" do
      assert Diff.diff(w("Text", size: 1), w("Text", size: 1.0)) ==
               [{:update, [], %{props: %{set: %{size: 1.0}, unset: []}}}]
    end

    test "changing one event gives exactly one update with set" do
      old = three_level()
      new = put_in_tree(old, [1, 2], &%{&1 | events: %{on_press: "store"}})

      assert Diff.diff(old, new) ==
               [{:update, [1, 2], %{events: %{set: %{on_press: "store"}, unset: []}}}]

      round_trip!(old, new)
    end

    test "removing an event puts it in unset" do
      old = three_level()
      new = put_in_tree(old, [1, 2], &%{&1 | events: %{}})

      assert Diff.diff(old, new) ==
               [{:update, [1, 2], %{events: %{set: %{}, unset: [:on_press]}}}]

      round_trip!(old, new)
    end

    test "changing one text node gives exactly one text update" do
      old = three_level()
      new = put_in_tree(old, [1, 1], fn _ -> "other text" end)

      assert Diff.diff(old, new) == [{:update, [1, 1], %{text: "other text"}}]
      round_trip!(old, new)
    end

    test "a prop and an event changed on one node give one update with both keys" do
      old = three_level()
      new = put_in_tree(old, [1, 2], &%{&1 | props: %{label: "Store"}, events: %{}})

      assert Diff.diff(old, new) == [
               {:update, [1, 2],
                %{
                  props: %{set: %{label: "Store"}, unset: []},
                  events: %{set: %{}, unset: [:on_press]}
                }}
             ]
    end

    test "unset keys are sorted" do
      old = w("Text", c: 1, a: 2, b: 3)
      assert [{:update, [], %{props: %{unset: [:a, :b, :c]}}}] = Diff.diff(old, w("Text"))
    end
  end

  describe "structure" do
    test "appending one child gives exactly one insert" do
      old = three_level()
      child = w("Text", [], ["new"])
      new = put_in_tree(old, [1], &%{&1 | children: &1.children ++ [child]})

      assert Diff.diff(old, new) == [{:insert, [1, 3], child}]
      round_trip!(old, new)
    end

    test "removing the last child gives exactly one remove" do
      old = three_level()
      new = put_in_tree(old, [1], &%{&1 | children: Enum.drop(&1.children, -1)})

      assert Diff.diff(old, new) == [{:remove, [1, 2]}]
      round_trip!(old, new)
    end

    test "removing a keyed child from the middle gives exactly one remove" do
      old = keyed_list(~w(a b c d))
      new = keyed_list(~w(a c d))

      assert Diff.diff(old, new) == [{:remove, [1]}]
      round_trip!(old, new)
    end

    test "changing a child's type gives one remove and one insert" do
      old = three_level()
      new = put_in_tree(old, [2], &%{&1 | type: "Label"})

      assert Diff.diff(old, new) == [{:remove, [2]}, {:insert, [2], Enum.at(new.children, 2)}]
      round_trip!(old, new)
    end

    test "changing a child's id gives one remove and one insert" do
      old = w("Column", [], [w("Text", [id: "a"], ["x"]), "y"])
      new = w("Column", [], [w("Text", [id: "b"], ["x"]), "y"])

      assert Diff.diff(old, new) == [{:remove, [0]}, {:insert, [0], hd(new.children)}]
      round_trip!(old, new)
    end

    test "roots with different types are replaced" do
      old = three_level()
      new = %{old | type: "Row"}
      assert Diff.diff(old, new) == [{:remove, []}, {:insert, [], new}]
      round_trip!(old, new)
    end

    test "roots with different ids are replaced" do
      old = three_level()
      new = %{old | id: "other"}
      assert Diff.diff(old, new) == [{:remove, []}, {:insert, [], new}]
      round_trip!(old, new)
    end

    test "a keyed child moved to another parent gives one remove and one insert" do
      moved = w("Text", [id: "m"], ["moved"])
      old = w("Column", [], [w("Row", [id: "a"], [moved]), w("Row", [id: "b"], [])])
      new = w("Column", [], [w("Row", [id: "a"], []), w("Row", [id: "b"], [moved])])

      assert Diff.diff(old, new) == [{:remove, [0, 0]}, {:insert, [1, 0], moved}]
      round_trip!(old, new)
    end

    test "unkeyed children are paired by position (documented churn)" do
      old = w("Column", [], ["a", "b", "c"])
      new = w("Column", [], ["a", "c"])

      assert Diff.diff(old, new) == [{:remove, [2]}, {:update, [1], %{text: "c"}}]
      round_trip!(old, new)
    end

    test "an unkeyed text and widget at the same position do not match" do
      old = w("Column", [], ["a"])
      new = w("Column", [], [w("Text")])

      assert Diff.diff(old, new) == [{:remove, [0]}, {:insert, [0], w("Text")}]
    end
  end

  describe "moves" do
    test "reversing 5 keyed children gives at most 4 moves and nothing else" do
      old = keyed_list(~w(a b c d e))
      new = keyed_list(~w(e d c b a))

      ops = round_trip!(old, new)
      assert Enum.all?(kinds(ops), &(&1 == :move))
      assert length(ops) <= 4
      assert ops != []
    end

    test "a prop change inside a moved child gives exactly one extra update" do
      child_fun = fn id -> [w("Text", [id: "t-#{id}", size: 1], [id])] end
      old = keyed_list(~w(a b c d e), child_fun)

      new =
        ~w(e d c b a)
        |> keyed_list(child_fun)
        |> put_in_tree([2, 0], &%{&1 | props: %{size: 2}})

      reverse_only = Diff.diff(old, keyed_list(~w(e d c b a), child_fun))
      ops = round_trip!(old, new)

      assert ops -- reverse_only == [{:update, [2, 0], %{props: %{set: %{size: 2}, unset: []}}}]
      assert length(ops) == length(reverse_only) + 1
      assert Enum.count(ops, &(elem(&1, 0) == :move)) == length(reverse_only)
    end

    test "rotating left by one gives exactly one move" do
      old = keyed_list(~w(a b c d e))
      new = keyed_list(~w(b c d e a))

      assert Diff.diff(old, new) == [{:move, [], 0, 4}]
      round_trip!(old, new)
    end

    test "rotating right by one gives exactly one move" do
      old = keyed_list(~w(a b c d e))
      new = keyed_list(~w(e a b c d))

      assert Diff.diff(old, new) == [{:move, [], 4, 0}]
      round_trip!(old, new)
    end

    test "keyed children around a matched unkeyed child need 2 moves" do
      old = w("Row", [], [w("Item", id: "k1"), "u", w("Item", id: "k2")])
      new = w("Row", [], [w("Item", id: "k2"), "u", w("Item", id: "k1")])

      ops = round_trip!(old, new)
      assert kinds(ops) == [:move, :move]
    end

    test "moves, removes and inserts in one parent round-trip" do
      old = keyed_list(~w(a b c d e f))
      new = keyed_list(~w(f x c a y e))

      ops = round_trip!(old, new)
      assert Enum.count(ops, &(elem(&1, 0) == :remove)) == 2
      assert Enum.count(ops, &(elem(&1, 0) == :insert)) == 2
    end
  end

  describe "arguments" do
    test "diff/2 raises ArgumentError when the old tree is not a widget" do
      assert_raise ArgumentError, ~r/old tree/, fn -> Diff.diff(%{type: "Text"}, w("Text")) end
    end

    test "diff/2 raises ArgumentError when the new tree is not a widget" do
      assert_raise ArgumentError, ~r/new tree/, fn -> Diff.diff(w("Text"), "Text") end
    end
  end

  describe "patch errors" do
    setup do
      %{tree: w("Column", [], [w("Row", [], ["text"]), "top text"])}
    end

    defp assert_patch_error(tree, ops, index, reason) do
      assert {:error, %{op: op, index: ^index, reason: ^reason, message: message}} =
               Diff.patch(tree, ops)

      if is_integer(index) and index < length(ops), do: assert(op == Enum.at(ops, index))
      assert is_binary(message)
    end

    test "a path that does not exist", %{tree: tree} do
      assert_patch_error(tree, [{:remove, [5, 0]}], 0, :path_not_found)
      assert_patch_error(tree, [{:update, [0, 3], %{text: "x"}}], 0, :path_not_found)
      assert_patch_error(tree, [{:insert, [1, 0], "x"}], 0, :path_not_found)
      assert_patch_error(tree, [{:move, [1], 0, 0}], 0, :path_not_found)
    end

    test "an index out of range", %{tree: tree} do
      assert_patch_error(tree, [{:insert, [3], "x"}], 0, :index_out_of_range)
      assert_patch_error(tree, [{:remove, [2]}], 0, :index_out_of_range)
      assert_patch_error(tree, [{:move, [], 0, 2}], 0, :index_out_of_range)
      assert_patch_error(tree, [{:move, [], 2, 0}], 0, :index_out_of_range)
    end

    test "the failing op's index is reported", %{tree: tree} do
      assert_patch_error(tree, [{:insert, [2], "x"}, {:remove, [9]}], 1, :index_out_of_range)
    end

    test "a text update on a widget", %{tree: tree} do
      assert_patch_error(tree, [{:update, [0], %{text: "x"}}], 0, :text_update_on_widget)
    end

    test "a props update on a text node", %{tree: tree} do
      changes = %{props: %{set: %{size: 1}, unset: []}}
      assert_patch_error(tree, [{:update, [1], changes}], 0, :widget_update_on_text)
    end

    test "ops that are not a proper list", %{tree: tree} do
      assert_patch_error(tree, :ops, nil, :invalid_ops)
      assert_patch_error(tree, [{:remove, [0]} | :tail], nil, :invalid_ops)
    end

    test "a tree that is not a widget" do
      assert_patch_error(%{type: "Column"}, [], nil, :not_a_widget)
    end

    test "a malformed op", %{tree: tree} do
      assert_patch_error(tree, [{:insert}], 0, :invalid_op)
      assert_patch_error(tree, [{:remove, [-1]}], 0, :invalid_op)
      assert_patch_error(tree, [{:move, [], 0, :x}], 0, :invalid_op)
      assert_patch_error(tree, [{:explode, []}], 0, :invalid_op)
    end

    test "invalid changes", %{tree: tree} do
      assert_patch_error(tree, [{:update, [], %{}}], 0, :invalid_changes)
      assert_patch_error(tree, [{:update, [], %{other: 1}}], 0, :invalid_changes)
      assert_patch_error(tree, [{:update, [], %{props: %{set: []}}}], 0, :invalid_changes)

      assert_patch_error(
        tree,
        [{:update, [], %{text: "x", props: %{set: %{}, unset: []}}}],
        0,
        :invalid_changes
      )
    end

    test "an invalid child", %{tree: tree} do
      assert_patch_error(tree, [{:insert, [0], :atom}], 0, :invalid_child)
      assert_patch_error(tree, [{:remove, []}, {:insert, [], "text"}], 1, :invalid_child)
    end

    test "an op after removing the root", %{tree: tree} do
      assert_patch_error(tree, [{:remove, []}, {:remove, [0]}], 1, :no_root)
    end

    test "ending with no root", %{tree: tree} do
      assert_patch_error(tree, [{:remove, []}], 1, :no_root)
    end

    test "inserting a root while one exists", %{tree: tree} do
      assert_patch_error(tree, [{:insert, [], w("Row")}], 0, :root_exists)
    end

    test "a target with malformed children", %{tree: tree} do
      bad = %{w("Row") | children: :bad}
      tree = %{tree | children: [bad]}
      assert_patch_error(tree, [{:insert, [0, 0], "x"}], 0, :path_not_found)
      assert_patch_error(tree, [{:remove, [0, 0]}], 0, :path_not_found)
    end

    test "garbage input never raises", %{tree: tree} do
      garbage = [
        nil,
        :x,
        [nil],
        [{:insert}],
        [{:remove, [-1]}],
        [{:update, [], %{}}],
        [{:update, [0], nil}],
        [{:insert, :path, "x"}],
        [{:insert, [0 | 1], "x"}],
        [{:move, [0, 0], 0, 0}],
        [{:update, [], %{props: %{set: %{}, unset: [:a | :b]}}}],
        [{:remove, []}, {:insert, [], %{__struct__: Widget}}]
      ]

      for ops <- garbage do
        assert {:error, %{reason: reason}} = Diff.patch(tree, ops), inspect(ops)
        assert is_atom(reason)
      end

      assert {:error, %{reason: :not_a_widget}} = Diff.patch(nil, nil)
      assert {:error, %{reason: :not_a_widget}} = Diff.patch(%{__struct__: Widget}, [])
    end

    test "unsetting a missing key is not an error", %{tree: tree} do
      assert {:ok, ^tree} = Diff.patch(tree, [{:update, [], %{props: %{set: %{}, unset: [:x]}}}])
    end
  end

  describe "properties" do
    test "round trip: patch(old, diff(old, new)) == {:ok, new}" do
      pairs =
        for seed <- @seeds,
            {old, new} <- WidgetTreeGen.pairs(seed, 200, WidgetTreeGen.edit_kinds()) do
          ops = Diff.diff(old, new)

          assert Diff.patch(old, ops) == {:ok, new},
                 replay(seed, old, new) <> "ops: #{inspect(ops, limit: :infinity)}"

          {old, new}
        end

      assert length(pairs) >= 500
    end

    test "no-op: diff(t, t) == []" do
      for seed <- @seeds, tree <- WidgetTreeGen.trees(seed, 100) do
        assert Diff.diff(tree, tree) == [], replay(seed, tree, tree)
      end
    end

    test "minimality: prop, event and text edits give one update per changed node" do
      for seed <- @seeds,
          {old, new} <- WidgetTreeGen.pairs(seed, 100, [:props, :events, :text]) do
        ops = Diff.diff(old, new)
        assert Enum.all?(kinds(ops), &(&1 == :update)), replay(seed, old, new)
        assert length(ops) == WidgetTreeGen.changed_nodes(old, new), replay(seed, old, new)
        assert Diff.patch(old, ops) == {:ok, new}, replay(seed, old, new)
      end
    end

    test "identity: reordering keyed children gives only moves" do
      results =
        for seed <- @seeds, {old, new} <- WidgetTreeGen.pairs(seed, 100, [:reorder]) do
          ops = Diff.diff(old, new)
          assert Enum.all?(kinds(ops), &(&1 == :move)), replay(seed, old, new)
          assert Diff.patch(old, ops) == {:ok, new}, replay(seed, old, new)
          ops != []
        end

      # Guard against a generator that never reorders anything.
      assert Enum.count(results, & &1) >= 50
    end

    test "generator: every generated and edited tree is valid" do
      trees = for seed <- @seeds, tree <- WidgetTreeGen.trees(seed, 100), do: {seed, tree}
      assert length(trees) >= 200

      for {seed, tree} <- trees do
        assert {:ok, _} = Widget.validate(tree), replay(seed, tree, tree)
      end

      for seed <- @seeds,
          {old, new} <- WidgetTreeGen.pairs(seed, 200, WidgetTreeGen.edit_kinds()) do
        assert {:ok, _} = Widget.validate(new), replay(seed, old, new)
      end
    end

    test "generator: trees mix text, keyed and unkeyed widgets" do
      nodes =
        for seed <- @seeds,
            tree <- WidgetTreeGen.trees(seed, 100),
            node <- flatten(tree),
            do: node

      assert Enum.any?(nodes, &is_binary/1)
      assert Enum.any?(nodes, &match?(%Widget{id: nil}, &1))
      assert Enum.any?(nodes, &match?(%Widget{id: id} when is_binary(id), &1))
    end
  end

  defp flatten(%Widget{children: children} = widget),
    do: [widget | Enum.flat_map(children, &flatten/1)]

  defp flatten(text), do: [text]

  defp put_in_tree(node, [], fun), do: fun.(node)

  defp put_in_tree(%Widget{children: children} = widget, [i | rest], fun) do
    %{widget | children: List.update_at(children, i, &put_in_tree(&1, rest, fun))}
  end
end
