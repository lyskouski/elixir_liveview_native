defmodule LiveViewNative.UI.Widgets.AdaptiveTest do
  # The Adaptive and AdaptiveLayout widget definitions (docs/adr/R-093.md,
  # D2): props, accessibility declarations, use from templates and their
  # place in core/0.
  use ExUnit.Case, async: true

  import LiveViewNative.Component, only: [sigil_LVN: 2]

  alias LiveViewNative.UI.{Template, Widget, WidgetDef, Widgets}
  alias LiveViewNative.UI.Widgets.{Adaptive, AdaptiveLayout, SafeArea}

  @generic %{decorative: false, role: :generic, name: nil, value: nil, state: %{}}

  defp props(module) do
    Enum.map(module.__widget_def__().props, &{&1.name, &1.type, &1.required, &1.default})
  end

  defp convert(template), do: Template.to_widget(template, widgets: Widgets.core())

  defp moduledoc(module) do
    assert {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(module)
    doc
  end

  test "Adaptive declares no props and no events" do
    def = Adaptive.__widget_def__()
    assert def.type == "Adaptive"
    assert props(Adaptive) == []
    assert def.events == %{}
  end

  test "AdaptiveLayout declares min_width and input, both optional with no default" do
    def = AdaptiveLayout.__widget_def__()
    assert def.type == "AdaptiveLayout"

    assert props(AdaptiveLayout) == [
             {:min_width, {:one_of, [:compact, :medium, :expanded]}, false, nil},
             {:input, {:one_of, [:touch, :pointer]}, false, nil}
           ]

    assert def.events == %{}
  end

  test "both are :generic with no name, value or state (1.3.1, 4.1.2)" do
    assert Adaptive.__widget_def__().accessibility == @generic
    assert AdaptiveLayout.__widget_def__().accessibility == @generic
  end

  test "neither has an :action prop, so neither adds a hotkey (2.1.4)" do
    for module <- [Adaptive, AdaptiveLayout] do
      refute Enum.any?(module.__widget_def__().props, &(&1.name == :action)), inspect(module)
    end
  end

  test "AdaptiveLayout rejects any other prop with :unknown_prop, so there is no platform prop" do
    for {prop, value} <- [platform: :ios, os: "android", target: :web, height: 800] do
      tree =
        Widget.new("Adaptive", [id: "a"], [
          Widget.new("AdaptiveLayout", [{prop, value}], [])
        ])

      assert {:error, [%{path: [0], reason: :unknown_prop, prop: ^prop}]} =
               WidgetDef.validate_tree(tree, Widgets.core()),
             inspect(prop)
    end
  end

  test "AdaptiveLayout rejects a min_width or input outside its values" do
    tree =
      Widget.new("Adaptive", [id: "a"], [
        Widget.new("AdaptiveLayout", [min_width: :huge], []),
        Widget.new("AdaptiveLayout", [input: :pen], [])
      ])

    assert {:error, [%{path: [0], prop: :min_width}, %{path: [1], prop: :input}]} =
             WidgetDef.validate_tree(tree, Widgets.core())
  end

  test "a ~LVN template converts min_width and input to atoms" do
    assigns = %{}

    rendered = ~LVN"""
    <Adaptive id="main"><AdaptiveLayout><Text id="a">A</Text></AdaptiveLayout><AdaptiveLayout min_width="expanded" input="pointer"><Text id="a">B</Text></AdaptiveLayout></Adaptive>
    """

    assert {:ok, %Widget{type: "Adaptive", id: "main", children: [default, wide]}} =
             convert(rendered)

    assert default.props == %{}
    assert wide.props == %{min_width: :expanded, input: :pointer}
  end

  test "core/0 has Adaptive, AdaptiveLayout and SafeArea right after GridView (R-024 adds four widgets after them)" do
    core = Widgets.core()
    assert length(core) == 63
    assert Enum.slice(core, 17, 4) == [Widgets.GridView, Adaptive, AdaptiveLayout, SafeArea]
  end

  test "each moduledoc has the props, the selection rule and an Accessibility section" do
    adaptive = moduledoc(Adaptive)

    for text <- [
          "Selection rule",
          "highest",
          "default layout",
          "## Accessibility",
          "1.3.1",
          "1.3.4",
          "1.4.10",
          "2.1.4",
          "2.4.3",
          "4.1.2",
          "docs/adr/R-093.md"
        ] do
      assert adaptive =~ text, text
    end

    layout = moduledoc(AdaptiveLayout)

    for text <- [":min_width", ":input", "no prop for a platform", "## Accessibility", "4.1.2"] do
      assert layout =~ text, text
    end
  end

  test "the Widgets moduledoc lists the three widgets and points at the ADR" do
    doc = moduledoc(Widgets)

    for text <- [
          "LiveViewNative.UI.Widgets.Adaptive",
          "LiveViewNative.UI.Widgets.AdaptiveLayout",
          "LiveViewNative.UI.Widgets.SafeArea",
          "docs/adr/R-093.md"
        ] do
      assert doc =~ text, text
    end
  end

  test "the definitions and the selection code name no platform (one code base)" do
    root = Path.expand("../../../..", __DIR__)

    for file <- ~w(lib/live_view_native/ui/widgets/adaptive.ex
                   lib/live_view_native/ui/widgets/adaptive_layout.ex
                   lib/live_view_native/ui/widgets/safe_area.ex
                   lib/live_view_native/ui/adaptive.ex
                   lib/live_view_native/ui/environment.ex) do
      source = File.read!(Path.join(root, file))
      refute source =~ ~r/:web\b|:ios\b|:android\b|:macos\b|:windows\b|:linux\b/, file
    end
  end
end
