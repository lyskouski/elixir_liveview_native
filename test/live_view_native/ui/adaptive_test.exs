defmodule LiveViewNative.UI.AdaptiveTest do
  # Layout selection and the Adaptive structure rules (docs/adr/R-093.md,
  # D4).
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.{Adaptive, Environment, Widget}
  alias LiveViewNativeTest.UI.AdaptiveAppLive

  doctest Adaptive

  defp env(width, input, insets \\ %{}) do
    {:ok, env} = Environment.new(width: width, input: input, insets: insets)
    env
  end

  defp phone, do: env(360, :touch, %{top: 47, bottom: 34})
  defp tablet, do: env(800, :touch, %{top: 24, bottom: 20})
  defp desktop, do: env(1280, :pointer)

  # The id of the marker Text of the chosen layout of the fixture.
  defp chosen(tree, env) do
    {:ok, resolved} = Adaptive.resolve(tree, env)
    %Widget{children: [%Widget{type: "Adaptive", children: [layout]}]} = resolved
    %Widget{type: "AdaptiveLayout", children: [content]} = layout
    marker(content)
  end

  defp marker(%Widget{id: "layout-" <> _ = id}), do: id
  defp marker(%Widget{children: children}), do: Enum.find_value(children, &marker/1)
  defp marker(_text), do: nil

  defp layout(props, children \\ []), do: Widget.new("AdaptiveLayout", props, children)
  defp text(id), do: Widget.new("Text", [id: id], [id])
  defp adaptive(children, id \\ "a"), do: Widget.new("Adaptive", [id: id], children)

  describe "selection" do
    test "the fixture picks default, medium, expanded and expanded+pointer" do
      tree = AdaptiveAppLive.tree()

      assert chosen(tree, env(360, :touch)) == "layout-default"
      assert chosen(tree, env(800, :touch)) == "layout-medium"
      assert chosen(tree, env(1280, :touch)) == "layout-expanded"
      assert chosen(tree, env(1280, :pointer)) == "layout-expanded-pointer"
    end

    test "the phone, tablet and desktop sizes of the ticket" do
      tree = AdaptiveAppLive.tree()

      assert chosen(tree, phone()) == "layout-default"
      assert chosen(tree, tablet()) == "layout-medium"
      assert chosen(tree, desktop()) == "layout-expanded-pointer"
    end

    test "width 320 (reflow, 1.4.10) picks the default" do
      assert chosen(AdaptiveAppLive.tree(), env(320, :touch)) == "layout-default"
      assert chosen(AdaptiveAppLive.tree(), env(320, :pointer)) == "layout-default"
    end

    test "only width counts, never orientation (1.3.4): 800 x 1280 and 1280 x 800" do
      # The environment has no height; a tablet turned sideways reports a
      # new width only.
      assert chosen(AdaptiveAppLive.tree(), env(800, :touch)) == "layout-medium"
      assert chosen(AdaptiveAppLive.tree(), env(1280, :touch)) == "layout-expanded"
    end

    test "a layout with input set beats one without on a min_width tie" do
      tree =
        adaptive([
          layout([], [text("d")]),
          layout([min_width: :medium], [text("m")]),
          layout([min_width: :medium, input: :touch], [text("mt")])
        ])

      {:ok, %Widget{children: [%Widget{children: [%Widget{id: "mt"}]}]}} =
        Adaptive.resolve(tree, env(700, :touch))

      {:ok, %Widget{children: [%Widget{children: [%Widget{id: "m"}]}]}} =
        Adaptive.resolve(tree, env(700, :pointer))
    end

    test "an input-only layout matches every width" do
      tree = adaptive([layout([], [text("d")]), layout([input: :pointer], [text("p")])])

      {:ok, %Widget{children: [%Widget{children: [%Widget{id: "p"}]}]}} =
        Adaptive.resolve(tree, env(320, :pointer))

      {:ok, %Widget{children: [%Widget{children: [%Widget{id: "d"}]}]}} =
        Adaptive.resolve(tree, env(1280, :touch))
    end

    test "the chosen layout loses min_width and input; the Adaptive keeps its id" do
      {:ok, resolved} = Adaptive.resolve(AdaptiveAppLive.tree(), desktop())
      [adaptive] = resolved.children
      assert adaptive.id == "main"
      assert [%Widget{type: "AdaptiveLayout", props: props}] = adaptive.children
      assert props == %{}
    end

    test "a nested Adaptive is resolved too" do
      inner =
        adaptive(
          [layout([], [text("inner-d")]), layout([min_width: :expanded], [text("inner-x")])],
          "inner"
        )

      tree = adaptive([layout([], [text("outer-d")]), layout([min_width: :medium], [inner])])

      {:ok, resolved} = Adaptive.resolve(tree, env(1280, :touch))

      assert [%Widget{children: [%Widget{id: "inner", children: [inner_layout]}]}] =
               resolved.children

      assert [%Widget{id: "inner-x"}] = inner_layout.children

      {:ok, resolved} = Adaptive.resolve(tree, env(700, :touch))
      assert [%Widget{children: [%Widget{children: [inner_layout]}]}] = resolved.children
      assert [%Widget{id: "inner-d"}] = inner_layout.children
    end

    test "a tree with no Adaptive is returned unchanged" do
      tree = Widget.new("Column", [], [text("a"), "text"])
      assert {:ok, result} = Adaptive.resolve(tree, desktop())
      assert result === tree
    end

    test "resolving twice gives the same tree for every pair of sizes" do
      tree = AdaptiveAppLive.tree()

      for a <- [phone(), tablet(), desktop()], b <- [phone(), tablet(), desktop()] do
        {:ok, once} = Adaptive.resolve(tree, a)
        assert Adaptive.resolve(once, b) == {:ok, once}
      end
    end

    test "layouts that are not chosen are absent (1.3.1, 4.1.2)" do
      {:ok, resolved} = Adaptive.resolve(AdaptiveAppLive.tree(), phone())
      ids = collect_ids(resolved)
      assert "layout-default" in ids
      refute Enum.any?(ids, &(&1 in ~w(layout-medium layout-expanded layout-expanded-pointer)))
      assert Enum.count(ids, &(&1 == "save")) == 1
    end
  end

  describe "structure errors" do
    test "an Adaptive with no default child" do
      tree = Widget.new("Column", [], [adaptive([layout([min_width: :medium], [text("m")])])])

      assert {:error, [error]} = Adaptive.resolve(tree, phone())
      assert %{path: [0], field: :children, reason: :missing_default_layout} = error
      assert error.message =~ "default layout"
    end

    test "an Adaptive with no children has no default" do
      assert {:error, [%{reason: :missing_default_layout, path: []}]} =
               Adaptive.resolve(adaptive([]), phone())
    end

    test "an Adaptive with two default children" do
      tree = adaptive([layout([], [text("a")]), layout([], [text("b")])])

      assert {:error, [error]} = Adaptive.resolve(tree, phone())
      assert %{path: [], field: :children, reason: :multiple_default_layouts} = error
      assert error.message =~ "0, 1"
    end

    test "two children with the same conditions" do
      tree =
        adaptive([
          layout([], [text("d")]),
          layout([min_width: :expanded], [text("x")]),
          layout([min_width: :expanded], [text("y")])
        ])

      assert {:error, [error]} = Adaptive.resolve(tree, phone())
      assert %{path: [], field: :children, reason: :duplicate_layout_conditions} = error
      assert error.message =~ "1 and 2"
    end

    test "min_width :compact without input is the same condition as the default" do
      tree = adaptive([layout([], [text("d")]), layout([min_width: :compact], [text("c")])])

      assert {:error, [%{reason: :duplicate_layout_conditions}]} =
               Adaptive.resolve(tree, phone())
    end

    test "a non-AdaptiveLayout child and a text child" do
      tree = adaptive([layout([], [text("d")]), text("stray"), "loose text"])

      assert {:error, [first, second]} = Adaptive.resolve(tree, phone())
      assert %{path: [], field: :children, reason: :invalid_adaptive_child} = first
      assert first.message =~ "child 1"
      assert first.message =~ "Text"
      assert %{path: [], reason: :invalid_adaptive_child} = second
      assert second.message =~ "child 2"
    end

    test "a missing id" do
      tree =
        Widget.new("Column", [], [
          text("x"),
          Widget.new("Adaptive", [], [layout([], [text("d")])])
        ])

      assert {:error, [error]} = Adaptive.resolve(tree, phone())
      assert %{path: [1], field: :id, reason: :missing_id} = error
    end

    test "an AdaptiveLayout at the root or under a Column is :not_in_adaptive" do
      assert {:error, [%{path: [], field: :type, reason: :not_in_adaptive}]} =
               Adaptive.resolve(layout([], [text("a")]), phone())

      tree = Widget.new("Column", [], [text("t"), layout([], [text("a")])])

      assert {:error, [%{path: [1], field: :type, reason: :not_in_adaptive} = error]} =
               Adaptive.resolve(tree, phone())

      assert error.message =~ "Column"
    end

    test "an error inside a layout that is not chosen is still reported" do
      bad_inner = adaptive([layout([min_width: :medium], [text("m")])], "inner")

      tree =
        adaptive([layout([], [text("d")]), layout([min_width: :expanded], [bad_inner])])

      for size <- [phone(), tablet(), desktop()] do
        assert {:error, [%{path: [1, 0], reason: :missing_default_layout}]} =
                 Adaptive.resolve(tree, size)
      end
    end

    test "errors come in pre-order" do
      tree =
        Widget.new("Column", [], [
          Widget.new("Adaptive", [], [text("x")]),
          layout([], [])
        ])

      assert {:error, errors} = Adaptive.resolve(tree, phone())

      assert Enum.map(errors, &{&1.path, &1.reason}) == [
               {[0], :missing_id},
               {[0], :invalid_adaptive_child},
               {[0], :missing_default_layout},
               {[1], :not_in_adaptive}
             ]
    end

    test ":invalid_prop_value when no WidgetDef checked the props" do
      tree =
        adaptive([
          layout([], [text("d")]),
          layout([min_width: :huge], [text("h")]),
          layout([input: :pen], [text("p")])
        ])

      assert {:error, [min_width, input]} = Adaptive.resolve(tree, phone())

      assert %{path: [1], field: :props, reason: :invalid_prop_value, prop: :min_width} =
               min_width

      assert %{path: [2], field: :props, reason: :invalid_prop_value, prop: :input} = input
    end

    test "never raises for values that are not widgets" do
      for bad <- [nil, "text", 42, %{type: "Adaptive"}, [1, 2]] do
        assert {:ok, ^bad} = Adaptive.resolve(bad, phone())
      end

      improper = %Widget{type: "Adaptive", id: "a", children: [layout([]) | :tail]}
      assert {:ok, ^improper} = Adaptive.resolve(improper, phone())
    end

    test "raises FunctionClauseError when the environment is not an Environment" do
      # Called through apply/3, so the compiler's type check does not flag
      # the deliberately wrong argument.
      assert_raise FunctionClauseError, fn ->
        apply(Adaptive, :resolve, [text("a"), %{width: 1}])
      end
    end
  end

  defp collect_ids(%Widget{id: id, children: children}),
    do: List.wrap(id) ++ Enum.flat_map(children, &collect_ids/1)

  defp collect_ids(_text), do: []
end
