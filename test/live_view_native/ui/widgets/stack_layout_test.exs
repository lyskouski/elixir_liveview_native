defmodule LiveViewNative.UI.Widgets.StackLayoutTest do
  # The stack layout widget definitions (docs/adr/R-021.md): props,
  # defaults, events, accessibility declarations, and use from templates.
  use ExUnit.Case, async: true

  import LiveViewNative.Component, only: [sigil_LVN: 2]

  alias LiveViewNative.UI.{Template, Widget, WidgetDef, Widgets}
  alias LiveViewNative.UI.Widgets.{Positioned, Stack, Wrap}

  @modules [Stack, Positioned, Wrap]

  @alignments [
    :top_start,
    :top_center,
    :top_end,
    :center_start,
    :center,
    :center_end,
    :bottom_start,
    :bottom_center,
    :bottom_end
  ]

  @generic %{decorative: false, role: :generic, name: nil, value: nil, state: %{}}

  # `{name, type, required, default}` of every prop, in declaration order.
  defp props(module) do
    Enum.map(module.__widget_def__().props, &{&1.name, &1.type, &1.required, &1.default})
  end

  defp convert(template), do: Template.to_widget(template, widgets: Widgets.core())

  defp moduledoc(module) do
    assert {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(module)
    doc
  end

  describe "Stack" do
    test "declares only alignment, with nine values and default :top_start, and no events" do
      def = Stack.__widget_def__()
      assert def.type == "Stack"
      assert props(Stack) == [{:alignment, {:one_of, @alignments}, false, :top_start}]
      assert def.events == %{}
      assert def.accessibility == @generic
    end

    test "a ~LVN template sets alignment and keeps the children in order" do
      assigns = %{}

      rendered = ~LVN"""
      <Stack alignment="bottom_end"><Text>Under</Text><Positioned top="4"><Text>Over</Text></Positioned></Stack>
      """

      assert {:ok, %Widget{type: "Stack", props: props, children: [under, over]}} =
               convert(rendered)

      assert props == %{alignment: :bottom_end}
      assert %Widget{type: "Text", children: ["Under"]} = under
      assert %Widget{type: "Positioned", props: %{top: 4}} = over
    end

    test "validate_tree fills the default and rejects an unknown alignment" do
      assert {:ok, %Widget{props: %{alignment: :top_start}}} =
               WidgetDef.validate_tree(Widget.new("Stack", []), Widgets.core())

      assert {:error, [%{reason: :invalid_prop_value, prop: :alignment}]} =
               WidgetDef.validate_tree(Widget.new("Stack", alignment: :middle), Widgets.core())
    end

    test "the moduledoc names the HTML class, contrast and the bare text caveat" do
      doc = moduledoc(Stack)
      assert doc =~ "lvn-stack"
      assert doc =~ "Accessibility:"
      assert doc =~ "contrast"
      assert doc =~ "SizedBox"
      assert doc =~ "`Text`"
    end
  end

  describe "Positioned" do
    test "declares top, bottom, start, end, width and height as optional numbers, in order" do
      def = Positioned.__widget_def__()
      assert def.type == "Positioned"

      assert props(Positioned) ==
               Enum.map(~w(top bottom start end width height)a, &{&1, :number, false, nil})

      assert def.events == %{}
      assert def.accessibility == @generic
    end

    test "a ~LVN template sets every prop, and a fractional size is a float" do
      assigns = %{}

      rendered = ~LVN"""
      <Positioned top="8" bottom="0" start="4" end="16" width="120.5" height="40"><Text>x</Text></Positioned>
      """

      assert {:ok, %Widget{type: "Positioned", props: props, children: [_]}} = convert(rendered)
      assert props == %{top: 8, bottom: 0, start: 4, end: 16, width: 120.5, height: 40}
      assert is_float(props.width)
    end

    test "the moduledoc names the HTML class and the Stack rule" do
      doc = moduledoc(Positioned)
      assert doc =~ "lvn-positioned"
      assert doc =~ "Accessibility:"
      assert doc =~ "direct child of a `Stack`"
      assert doc =~ "minimum"
    end
  end

  describe "Wrap" do
    test "declares direction, spacing, run_spacing, alignment and cross_alignment, in order" do
      def = Wrap.__widget_def__()
      assert def.type == "Wrap"

      assert props(Wrap) == [
               {:direction, {:one_of, [:horizontal, :vertical]}, false, :horizontal},
               {:spacing, :number, false, nil},
               {:run_spacing, :number, false, nil},
               {:alignment,
                {:one_of, [:start, :center, :end, :space_between, :space_around, :space_evenly]},
                false, :start},
               {:cross_alignment, {:one_of, [:start, :center, :end]}, false, :start}
             ]

      assert def.events == %{}
      assert def.accessibility == @generic
    end

    test "a ~LVN template sets every prop" do
      assigns = %{}

      rendered = ~LVN"""
      <Wrap direction="vertical" spacing="8" run-spacing="4.5" alignment="space_between" cross-alignment="center"><Text>a</Text><Text>b</Text></Wrap>
      """

      assert {:ok, %Widget{type: "Wrap", props: props, children: [_, _]}} = convert(rendered)

      assert props == %{
               direction: :vertical,
               spacing: 8,
               run_spacing: 4.5,
               alignment: :space_between,
               cross_alignment: :center
             }
    end

    test "validate_tree fills the defaults and rejects unknown enum values" do
      assert {:ok, %Widget{props: props}} =
               WidgetDef.validate_tree(Widget.new("Wrap", []), Widgets.core())

      assert props == %{direction: :horizontal, alignment: :start, cross_alignment: :start}

      for {prop, value} <- [direction: :diagonal, cross_alignment: :stretch, alignment: :middle] do
        assert {:error, [%{reason: :invalid_prop_value, prop: ^prop}]} =
                 WidgetDef.validate_tree(Widget.new("Wrap", [{prop, value}]), Widgets.core())
      end
    end

    test "the moduledoc names the HTML class and the vertical wrap limit" do
      doc = moduledoc(Wrap)
      assert doc =~ "lvn-wrap"
      assert doc =~ "Accessibility:"
      assert doc =~ "bounded"
    end
  end

  describe "all stack layout widgets" do
    test "none declares an event or an :action prop, so no hotkey applies (2.1.4)" do
      for module <- @modules do
        def = module.__widget_def__()
        assert def.events == %{}, inspect(module)
        refute Enum.any?(def.props, &(&1.name == :action)), inspect(module)
      end
    end

    test "all are :generic and none is decorative (1.3.1, 4.1.2)" do
      for module <- @modules do
        assert module.__widget_def__().accessibility == @generic, inspect(module)
      end
    end

    test "are the last three of core/0, after Flexible, in the order Stack, Positioned, Wrap" do
      core = Widgets.core()
      assert length(core) == 15
      assert Enum.take(core, -4) == [Widgets.Flexible | @modules]
    end
  end
end
