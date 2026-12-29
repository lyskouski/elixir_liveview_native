defmodule LiveViewNative.UI.Widgets.ScrollingListTest do
  # The scrolling list widget definitions (docs/adr/R-022.md): props,
  # defaults, events, accessibility declarations, use from templates and
  # their place in core/0.
  use ExUnit.Case, async: true

  import LiveViewNative.Component, only: [sigil_LVN: 2]

  alias LiveViewNative.UI.{Template, Widget, WidgetDef, Widgets}
  alias LiveViewNative.UI.Widgets.{ListView, ScrollView}

  @modules [ScrollView, ListView]

  # `{name, type, required, default}` of every prop, in declaration order.
  defp props(module) do
    Enum.map(module.__widget_def__().props, &{&1.name, &1.type, &1.required, &1.default})
  end

  defp convert(template), do: Template.to_widget(template, widgets: Widgets.core())

  defp moduledoc(module) do
    assert {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(module)
    doc
  end

  describe "ScrollView" do
    test "declares label, direction and height, in order, and no events" do
      def = ScrollView.__widget_def__()
      assert def.type == "ScrollView"

      assert props(ScrollView) == [
               {:label, :string, true, nil},
               {:direction, {:one_of, [:vertical, :horizontal]}, false, :vertical},
               {:height, :number, false, nil}
             ]

      assert def.events == %{}
    end

    test "is a :group named by :label and not decorative (1.3.1, 4.1.2)" do
      assert ScrollView.__widget_def__().accessibility ==
               %{decorative: false, role: :group, name: {:prop, :label}, value: nil, state: %{}}
    end

    test "a ~LVN template sets every prop and keeps the children in order" do
      assigns = %{}

      rendered = ~LVN"""
      <ScrollView label="Notes" direction="horizontal" height="240"><Text>a</Text><Text>b</Text></ScrollView>
      """

      assert {:ok, %Widget{type: "ScrollView", props: props, children: [a, b]}} =
               convert(rendered)

      assert props == %{label: "Notes", direction: :horizontal, height: 240}
      assert %Widget{type: "Text", children: ["a"]} = a
      assert %Widget{type: "Text", children: ["b"]} = b
    end

    test "validate_tree fills the default and rejects a missing label and :diagonal" do
      assert {:ok, %Widget{props: %{label: "Notes", direction: :vertical}}} =
               WidgetDef.validate_tree(Widget.new("ScrollView", label: "Notes"), Widgets.core())

      assert {:error, [%{reason: :missing_required_prop, prop: :label}]} =
               WidgetDef.validate_tree(Widget.new("ScrollView", []), Widgets.core())

      assert {:error, [%{reason: :invalid_prop_value, prop: :direction}]} =
               WidgetDef.validate_tree(
                 Widget.new("ScrollView", label: "Notes", direction: :diagonal),
                 Widgets.core()
               )
    end

    test "the moduledoc names the HTML class, the tab stop and the ADR" do
      doc = moduledoc(ScrollView)
      assert doc =~ "lvn-scroll-view"
      assert doc =~ "Accessibility:"
      assert doc =~ ~s(tabindex="0")
      assert doc =~ "docs/adr/R-022.md"
    end
  end

  describe "ListView" do
    test "declares label, stream, spacing and height, in order" do
      def = ListView.__widget_def__()
      assert def.type == "ListView"

      assert props(ListView) == [
               {:label, :string, true, nil},
               {:stream, :string, false, nil},
               {:spacing, :number, false, nil},
               {:height, :number, false, nil}
             ]
    end

    test "declares only on_select, with a :string value" do
      events = ListView.__widget_def__().events
      assert Map.keys(events) == [:on_select]
      assert events.on_select.value == :string
    end

    test "is a :list named by :label and not decorative (1.3.1, 4.1.2)" do
      assert ListView.__widget_def__().accessibility ==
               %{decorative: false, role: :list, name: {:prop, :label}, value: nil, state: %{}}
    end

    test "a ~LVN template sets every prop and binds on_select" do
      assigns = %{}

      rendered = ~LVN"""
      <ListView id="notes" label="Notes" stream="notes" spacing="8" on_select="open" />
      """

      assert {:ok, %Widget{type: "ListView", id: "notes", props: props, events: events}} =
               convert(rendered)

      assert props == %{label: "Notes", stream: "notes", spacing: 8}
      assert events == %{on_select: "open"}
    end

    test "a ~LVN template keeps static items with their ids, in order" do
      assigns = %{}

      rendered = ~LVN"""
      <ListView id="notes" label="Notes" height="240.5"><Text id="a">A</Text><Text id="b">B</Text></ListView>
      """

      assert {:ok, %Widget{props: %{height: 240.5}, children: [a, b]}} = convert(rendered)
      assert %Widget{id: "a"} = a
      assert %Widget{id: "b"} = b
    end

    test "validate_tree rejects a missing label" do
      assert {:error, [%{reason: :missing_required_prop, prop: :label}]} =
               WidgetDef.validate_tree(Widget.new("ListView", id: "notes"), Widgets.core())
    end

    test "the moduledoc names the HTML classes, the modes and the limits" do
      doc = moduledoc(ListView)

      for text <- [
            "lvn-list-view",
            "lvn-list-view__select",
            "Static mode",
            "Stream mode",
            "list_item/3",
            "untrusted",
            "ScreenHost",
            "Accessibility:",
            "docs/adr/R-022.md"
          ] do
        assert doc =~ text, text
      end
    end
  end

  describe "both widgets" do
    test "neither declares an :action prop, so no hotkey names an item (2.1.4)" do
      for module <- @modules do
        refute Enum.any?(module.__widget_def__().props, &(&1.name == :action)), inspect(module)
      end
    end

    test "are the last two of core/0, after Wrap, in the order ScrollView, ListView" do
      core = Widgets.core()
      assert length(core) == 17
      assert Enum.take(core, -3) == [Widgets.Wrap | @modules]
    end

    test "the Widgets moduledoc lists both and points at the ADR" do
      doc = moduledoc(Widgets)
      assert doc =~ "LiveViewNative.UI.Widgets.ScrollView"
      assert doc =~ "LiveViewNative.UI.Widgets.ListView"
      assert doc =~ "docs/adr/R-022.md"
    end

    test "no widget definition names a platform (one code base for every platform)" do
      dir = Path.expand("../../../../lib/live_view_native/ui/widgets", __DIR__)
      files = Path.wildcard(Path.join(dir, "*.ex"))
      assert Path.join(dir, "list_view.ex") in files
      assert Path.join(dir, "scroll_view.ex") in files

      for file <- files do
        refute File.read!(file) =~ ~r/:web|:ios|:android|:macos|:windows|:linux/, file
      end
    end
  end
end
