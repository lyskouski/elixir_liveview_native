defmodule LiveViewNative.UI.Widgets.GridViewTest do
  # The GridView widget definition (docs/adr/R-023.md): props,
  # accessibility declaration, use from templates and its place in core/0.
  use ExUnit.Case, async: true

  import LiveViewNative.Component, only: [sigil_LVN: 2]

  alias LiveViewNative.UI.{Template, Widget, WidgetDef, Widgets}
  alias LiveViewNative.UI.Widgets.GridView

  # `{name, type, required, default}` of every prop, in declaration order.
  defp props(module) do
    Enum.map(module.__widget_def__().props, &{&1.name, &1.type, &1.required, &1.default})
  end

  defp convert(template), do: Template.to_widget(template, widgets: Widgets.core())

  defp moduledoc(module) do
    assert {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(module)
    doc
  end

  test "declares label, columns, max_item_extent, spacing and run_spacing, in order, no events" do
    def = GridView.__widget_def__()
    assert def.type == "GridView"

    assert props(GridView) == [
             {:label, :string, true, nil},
             {:columns, :integer, false, nil},
             {:max_item_extent, :number, false, nil},
             {:spacing, :number, false, nil},
             {:run_spacing, :number, false, nil}
           ]

    assert def.events == %{}
  end

  test "is a :list named by :label and not decorative (1.3.1, 4.1.2)" do
    assert GridView.__widget_def__().accessibility ==
             %{decorative: false, role: :list, name: {:prop, :label}, value: nil, state: %{}}
  end

  test "has no :action prop, so it has no hotkey of its own (2.1.4)" do
    refute Enum.any?(GridView.__widget_def__().props, &(&1.name == :action))
  end

  test "a ~LVN template with columns, spacing and run_spacing converts with typed values" do
    assigns = %{}

    rendered = ~LVN"""
    <GridView id="photos" label="Photos" columns="3" spacing="8" run_spacing="12"><Text id="a">A</Text><Text id="b">B</Text></GridView>
    """

    assert {:ok, %Widget{type: "GridView", id: "photos", props: props, children: [a, b]}} =
             convert(rendered)

    assert props == %{label: "Photos", columns: 3, spacing: 8, run_spacing: 12}
    assert %Widget{id: "a"} = a
    assert %Widget{id: "b"} = b
  end

  test "a ~LVN template with max_item_extent converts to a float" do
    assigns = %{}

    rendered = ~LVN"""
    <GridView id="photos" label="Photos" max_item_extent="200.5" />
    """

    assert {:ok, %Widget{type: "GridView", props: props}} = convert(rendered)
    assert props == %{label: "Photos", max_item_extent: 200.5}
  end

  test "validate_tree rejects a missing label and a string columns value" do
    assert {:error, [%{reason: :missing_required_prop, prop: :label}]} =
             WidgetDef.validate_tree(Widget.new("GridView", id: "g", columns: 3), Widgets.core())

    assert {:error, [%{prop: :columns} = error]} =
             WidgetDef.validate_tree(
               Widget.new("GridView", id: "g", label: "G", columns: "3"),
               Widgets.core()
             )

    assert error.reason in [:invalid_prop_type, :invalid_prop_value]

    assert {:ok, %Widget{props: %{label: "G", columns: 3}}} =
             WidgetDef.validate_tree(
               Widget.new("GridView", id: "g", label: "G", columns: 3),
               Widgets.core()
             )
  end

  test "core/0 has GridView right after ListView (R-093 adds three widgets after it)" do
    core = Widgets.core()
    assert length(core) == 38
    assert Enum.slice(core, 16, 2) == [Widgets.ListView, GridView]
  end

  test "the moduledoc names the classes, the layout rule, the limits and the ADR" do
    doc = moduledoc(GridView)

    for text <- [
          "lvn-grid-view",
          "lvn-grid-view__item",
          "exactly one of `:columns` and `:max_item_extent`",
          "ScreenHost",
          "Accessibility:",
          "ScrollView",
          "docs/adr/R-023.md"
        ] do
      assert doc =~ text, text
    end
  end

  test "the Widgets moduledoc lists GridView and points at the ADR" do
    doc = moduledoc(Widgets)
    assert doc =~ "LiveViewNative.UI.Widgets.GridView"
    assert doc =~ "docs/adr/R-023.md"
  end

  test "the widget definition names no platform (one code base for every platform)" do
    file = Path.expand("../../../../lib/live_view_native/ui/widgets/grid_view.ex", __DIR__)
    assert File.exists?(file)
    refute File.read!(file) =~ ~r/:web|:ios|:android|:macos|:windows|:linux/
  end
end
