defmodule LiveViewNative.UI.Widgets.SafeAreaTest do
  # The SafeArea widget definition (docs/adr/R-093.md, D2).
  use ExUnit.Case, async: true

  import LiveViewNative.Component, only: [sigil_LVN: 2]

  alias LiveViewNative.UI.{Template, Widget, WidgetDef, Widgets}
  alias LiveViewNative.UI.Widgets.SafeArea

  defp props(module) do
    Enum.map(module.__widget_def__().props, &{&1.name, &1.type, &1.required, &1.default})
  end

  defp moduledoc(module) do
    assert {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(module)
    doc
  end

  test "declares the four physical edges, default true, and minimum, default 0, no events" do
    def = SafeArea.__widget_def__()
    assert def.type == "SafeArea"

    assert props(SafeArea) == [
             {:top, :boolean, false, true},
             {:right, :boolean, false, true},
             {:bottom, :boolean, false, true},
             {:left, :boolean, false, true},
             {:minimum, :number, false, 0}
           ]

    assert def.events == %{}
  end

  test "is :generic with no name, value or state, and has no :action prop (1.3.1, 2.1.4, 4.1.2)" do
    assert SafeArea.__widget_def__().accessibility ==
             %{decorative: false, role: :generic, name: nil, value: nil, state: %{}}

    refute Enum.any?(SafeArea.__widget_def__().props, &(&1.name == :action))
  end

  test "validate_tree fills the defaults" do
    assert {:ok, %Widget{props: props}} =
             WidgetDef.validate_tree(Widget.new("SafeArea", id: "s"), Widgets.core())

    assert props == %{top: true, right: true, bottom: true, left: true, minimum: 0}
  end

  test "a ~LVN template converts top=\"false\" and minimum=\"16\"" do
    assigns = %{}

    rendered = ~LVN"""
    <SafeArea id="safe" top="false" minimum="16"><Text>Hi</Text></SafeArea>
    """

    assert {:ok, %Widget{type: "SafeArea", id: "safe", props: props}} =
             Template.to_widget(rendered, widgets: Widgets.core())

    # Template.to_widget/2 returns the default-filled tree.
    assert props == %{top: false, right: true, bottom: true, left: true, minimum: 16}
  end

  test "the moduledoc names the edges, the padding rule and an Accessibility section" do
    doc = moduledoc(SafeArea)

    for text <- [
          "physical",
          "larger of the system inset and",
          "lvn-safe-area--no-",
          "--lvn-safe-minimum",
          "viewport-fit=cover",
          "## Accessibility",
          "1.4.4",
          "1.4.10",
          "2.4.7",
          "4.1.2",
          "docs/adr/R-093.md"
        ] do
      assert doc =~ text, text
    end
  end
end
