defmodule LiveViewNative.UI.Widgets.BoxLayoutTest do
  # The box layout widget definitions (docs/adr/R-020.md): props, defaults,
  # events, accessibility declarations, and use from templates.
  use ExUnit.Case, async: true

  import LiveViewNative.Component, only: [sigil_LVN: 2]

  alias LiveViewNative.UI.{Template, Widget, Widgets}

  alias LiveViewNative.UI.Widgets.{
    Align,
    Center,
    Container,
    Expanded,
    Flexible,
    Padding,
    SizedBox,
    Spacer
  }

  @box_modules [Container, Padding, Center, Align, SizedBox, Spacer, Expanded, Flexible]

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
  @decorative %{decorative: true, role: nil, name: nil, value: nil, state: %{}}

  # `{name, type, required, default}` of every prop, in declaration order.
  defp props(module) do
    Enum.map(module.__widget_def__().props, &{&1.name, &1.type, &1.required, &1.default})
  end

  defp optional_numbers(names), do: Enum.map(names, &{&1, :number, false, nil})

  defp convert(template), do: Template.to_widget(template, widgets: Widgets.core())

  describe "Container" do
    test "has the size props and the color token, in order, and no events" do
      def = Container.__widget_def__()
      assert def.type == "Container"

      assert props(Container) ==
               optional_numbers(
                 ~w(padding padding_x padding_y margin margin_x margin_y width height border radius)a
               ) ++ [{:color, {:one_of, [:background, :surface, :primary]}, false, nil}]

      assert def.events == %{}
      assert def.accessibility == @generic
    end

    test "a ~LVN template sets padding and color" do
      assigns = %{}

      rendered = ~LVN"""
      <Container padding="16" color="surface"><Text>Hi</Text></Container>
      """

      assert {:ok, %Widget{type: "Container", props: props, children: [text]}} =
               convert(rendered)

      assert props == %{padding: 16, color: :surface}
      assert %Widget{type: "Text", children: ["Hi"]} = text
    end

    test "a fractional size from a template is a float" do
      assert {:ok, %Widget{props: %{width: 20.5}}} = convert(~s(<Container width="20.5" />))
    end
  end

  describe "Padding" do
    test "has padding, padding_x and padding_y, and no events" do
      def = Padding.__widget_def__()
      assert def.type == "Padding"
      # Each also takes a spacing token since R-029 (docs/adr/R-029.md, D4).
      space = {:or, [:number, {:one_of, [:xs, :s, :m, :l, :xl]}]}

      assert props(Padding) ==
               Enum.map(~w(padding padding_x padding_y)a, &{&1, space, false, nil})

      assert def.events == %{}
      assert def.accessibility == @generic
    end

    test "a template sets padding_x" do
      assert {:ok, %Widget{type: "Padding", props: %{padding_x: 8}}} =
               convert(~s(<Padding padding_x="8"><Text>x</Text></Padding>))
    end
  end

  describe "Center" do
    test "has no props and no events" do
      def = Center.__widget_def__()
      assert def.type == "Center"
      assert props(Center) == []
      assert def.events == %{}
      assert def.accessibility == @generic
    end

    test "a template builds it" do
      assert {:ok, %Widget{type: "Center", props: %{}, children: [_]}} =
               convert(~s(<Center><Text>x</Text></Center>))
    end
  end

  describe "Align" do
    test "has alignment with nine values and default :center, and no events" do
      def = Align.__widget_def__()
      assert def.type == "Align"
      assert props(Align) == [{:alignment, {:one_of, @alignments}, false, :center}]
      assert def.events == %{}
      assert def.accessibility == @generic
    end

    test "a template sets alignment" do
      assert {:ok, %Widget{type: "Align", props: %{alignment: :bottom_end}}} =
               convert(~s(<Align alignment="bottom_end"><Text>x</Text></Align>))
    end
  end

  describe "SizedBox" do
    test "has width and height, and no events" do
      def = SizedBox.__widget_def__()
      assert def.type == "SizedBox"
      assert props(SizedBox) == optional_numbers(~w(width height)a)
      assert def.events == %{}
      assert def.accessibility == @generic
    end

    test "a template sets width and height" do
      assert {:ok, %Widget{type: "SizedBox", props: %{width: 24, height: 8}}} =
               convert(~s(<SizedBox width="24" height="8" />))
    end
  end

  describe "Spacer" do
    test "has flex with default 1, no events, and is decorative" do
      def = Spacer.__widget_def__()
      assert def.type == "Spacer"
      assert props(Spacer) == [{:flex, :integer, false, 1}]
      assert def.events == %{}
      assert def.accessibility == @decorative
    end

    test "a template sets flex" do
      assert {:ok, %Widget{type: "Spacer", props: %{flex: 3}}} = convert(~s(<Spacer flex="3" />))
    end
  end

  describe "Expanded" do
    test "has flex with default 1, and no events" do
      def = Expanded.__widget_def__()
      assert def.type == "Expanded"
      assert props(Expanded) == [{:flex, :integer, false, 1}]
      assert def.events == %{}
      assert def.accessibility == @generic
    end

    test "a template sets flex" do
      assert {:ok, %Widget{type: "Expanded", props: %{flex: 2}}} =
               convert(~s(<Expanded flex="2"><Text>x</Text></Expanded>))
    end
  end

  describe "Flexible" do
    test "has flex (default 1) and fit (default :loose), and no events" do
      def = Flexible.__widget_def__()
      assert def.type == "Flexible"

      assert props(Flexible) == [
               {:flex, :integer, false, 1},
               {:fit, {:one_of, [:loose, :tight]}, false, :loose}
             ]

      assert def.events == %{}
      assert def.accessibility == @generic
    end

    test "a template sets fit and flex" do
      assert {:ok, %Widget{type: "Flexible", props: %{fit: :tight, flex: 2}}} =
               convert(~s(<Flexible fit="tight" flex="2"><Text>x</Text></Flexible>))
    end
  end

  describe "all box layout widgets" do
    test "none declares an event, so none can carry a hotkey (2.1.4)" do
      for module <- @box_modules do
        assert module.__widget_def__().events == %{}, inspect(module)
      end
    end

    test "only Spacer is decorative (1.3.1, 4.1.2)" do
      decorative = Enum.filter(@box_modules, & &1.__widget_def__().accessibility.decorative)
      assert decorative == [Spacer]
    end

    test "are part of core/0 after Button, in order" do
      assert Widgets.core() |> Enum.drop(4) |> Enum.take(length(@box_modules)) == @box_modules
    end

    test "every module has a moduledoc" do
      for module <- @box_modules do
        assert {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(module),
               inspect(module)

        assert doc =~ "Accessibility:", inspect(module)
      end
    end
  end
end
