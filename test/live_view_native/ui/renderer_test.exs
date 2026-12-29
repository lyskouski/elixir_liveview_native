defmodule LiveViewNative.UI.RendererTest do
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.{Diff, Renderer, TestRenderer, WidgetTreeGen}

  @seed 606

  test "the behaviour declares render/2 and apply_ops/2" do
    assert Enum.sort(Renderer.behaviour_info(:callbacks)) == [apply_ops: 2, render: 2]
  end

  test "TestRenderer implements the behaviour" do
    assert Renderer in TestRenderer.module_info(:attributes)[:behaviour]
  end

  describe "contract (a): render(old) then apply_ops(diff(old, new)) equals new" do
    test "for 200 generated pairs with every edit kind" do
      pairs = WidgetTreeGen.pairs(@seed, 200, WidgetTreeGen.edit_kinds())
      assert length(pairs) == 200

      for {old, new} <- pairs do
        replay = """
        seed: #{@seed}
        old: #{inspect(old, pretty: true, limit: :infinity)}
        new: #{inspect(new, pretty: true, limit: :infinity)}
        """

        assert {:ok, state} = TestRenderer.render(old, []), replay
        ops = Diff.diff(old, new)
        assert {:ok, state} = TestRenderer.apply_ops(state, ops), replay
        assert TestRenderer.tree(state) == new, replay
        assert {:ok, fresh} = TestRenderer.render(new, []), replay
        assert TestRenderer.tree(state) == TestRenderer.tree(fresh), replay
        assert TestRenderer.text(state) == TestRenderer.text(fresh), replay
        assert List.last(TestRenderer.log(state)) == {:apply_ops, ops}, replay
      end
    end
  end
end
