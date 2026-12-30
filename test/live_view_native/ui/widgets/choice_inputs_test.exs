defmodule LiveViewNative.UI.Widgets.ChoiceInputsTest do
  # Slider, Dropdown, DropdownItem and DatePicker (docs/adr/R-027.md):
  # definitions, templates, exact HTML, render errors, events end to end,
  # accessibility, keyboard and hotkeys. Not async: the event tests run a
  # LiveView under the shared test endpoint.
  use ExUnit.Case, async: false
  use LiveViewNative.UI.Test

  import LiveViewNative.Component, only: [sigil_LVN: 2]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias LiveViewNative.UI.{
    Action,
    Event,
    HTMLRenderer,
    Template,
    TestRenderer,
    Widget,
    WidgetDef,
    Widgets
  }

  alias LiveViewNative.UI.Action.Keymap
  alias LiveViewNativeTest.UI.ChoiceInputsAppLive
  alias LiveViewNative.UI.Widgets.{DatePicker, Dropdown, DropdownItem, Slider}

  @endpoint LiveViewNativeTest.Endpoint

  @modules [Slider, Dropdown, DropdownItem, DatePicker]
  @types ~w(Slider Dropdown DatePicker)
  @evil "<b>&\""
  @evil_escaped "&lt;b&gt;&amp;&quot;"

  defp item(value, label, extra \\ []),
    do: Widget.new("DropdownItem", Keyword.merge([label: label, value: value], extra))

  defp items, do: [item("s", "Small"), item("m", "Medium")]

  # Each type with its required props (and items for a Dropdown), plus `extra`.
  defp input(type, extra \\ [])
  defp input("Slider", extra), do: Widget.new("Slider", Keyword.merge([label: "Volume"], extra))

  defp input("Dropdown", extra),
    do: Widget.new("Dropdown", Keyword.merge([label: "Size"], extra), items())

  defp input("DatePicker", extra),
    do: Widget.new("DatePicker", Keyword.merge([label: "Start"], extra))

  defp bound(type, extra \\ []),
    do: input(type, Keyword.merge([id: "f", events: [on_change: "c"]], extra))

  defp html!(tree, opts \\ []) do
    assert {:ok, state} = HTMLRenderer.render(tree, opts)
    HTMLRenderer.html(state)
  end

  defp errors!(tree, opts \\ []) do
    assert {:error, errors} = HTMLRenderer.render(tree, opts)
    errors
  end

  defp state(tree) do
    {:ok, state} = TestRenderer.render(tree, defs: Widgets.core())
    state
  end

  defp keymap!(actions) do
    {:ok, keymap} = Keymap.new(Enum.map(actions, &Action.new!/1))
    keymap
  end

  # The JS push command an input carries, HTML-escaped as `attrs/1` does.
  defp push(handler, id) do
    [
      [
        "push",
        %{"event" => handler, "value" => %{"lvn_event" => "on_change", "lvn_widget" => id}}
      ]
    ]
    |> Jason.encode!()
    |> Phoenix.HTML.html_escape()
    |> Phoenix.HTML.safe_to_string()
  end

  defp attribute_names(html) do
    html
    |> Floki.parse_fragment!()
    |> Floki.find("*")
    |> Enum.flat_map(fn {_tag, attrs, _} -> Enum.map(attrs, &elem(&1, 0)) end)
  end

  # The text a screen reader takes as the name of the control inside a
  # `<label>`: the label's text outside aria-hidden nodes and outside the
  # `<select>` (whose options are its value, not its name).
  defp label_name(html) do
    html
    |> Floki.parse_fragment!()
    |> Floki.find("label")
    |> Floki.filter_out("[aria-hidden=true]")
    |> Floki.filter_out("select")
    |> Floki.text()
  end

  defp summary(error), do: {error.reason, error.path, error.field, Map.get(error, :prop)}

  describe "definitions" do
    test "Slider declares label, value, min, max, step, value_text and disabled" do
      d = Slider.__widget_def__()
      assert d.type == "Slider"

      assert Enum.map(d.props, &{&1.name, &1.type, &1.required, &1.default}) == [
               {:label, :string, true, nil},
               {:value, :number, false, 0},
               {:min, :number, false, 0},
               {:max, :number, false, 100},
               {:step, :number, false, 1},
               {:value_text, :string, false, nil},
               {:disabled, :boolean, false, false},
               {:field, :string, false, nil},
               {:error, :string, false, nil}
             ]

      assert d.events == %{on_change: %{name: :on_change, value: :number}}

      assert d.accessibility == %{
               decorative: false,
               role: :slider,
               name: {:prop, :label},
               value: {:prop, :value},
               description: {:prop, :error},
               state: %{disabled: {:prop, :disabled}, invalid: {:present, :error}}
             }
    end

    test "Dropdown declares label, value, placeholder and disabled" do
      d = Dropdown.__widget_def__()
      assert d.type == "Dropdown"

      assert Enum.map(d.props, &{&1.name, &1.type, &1.required, &1.default}) == [
               {:label, :string, true, nil},
               {:value, :string, false, nil},
               {:placeholder, :string, false, nil},
               {:disabled, :boolean, false, false},
               {:field, :string, false, nil},
               {:error, :string, false, nil}
             ]

      assert d.events == %{on_change: %{name: :on_change, value: :string}}

      assert d.accessibility == %{
               decorative: false,
               role: :combobox,
               name: {:prop, :label},
               value: {:prop, :value},
               description: {:prop, :error},
               state: %{disabled: {:prop, :disabled}, invalid: {:present, :error}}
             }
    end

    test "DropdownItem declares label, value and disabled, and no events" do
      d = DropdownItem.__widget_def__()
      assert d.type == "DropdownItem"

      assert Enum.map(d.props, &{&1.name, &1.type, &1.required, &1.default}) == [
               {:label, :string, true, nil},
               {:value, :string, true, nil},
               {:disabled, :boolean, false, false}
             ]

      assert d.events == %{}

      assert d.accessibility == %{
               decorative: false,
               role: :option,
               name: {:prop, :label},
               value: nil,
               state: %{disabled: {:prop, :disabled}}
             }
    end

    test "DatePicker declares label, value, min, max and disabled" do
      d = DatePicker.__widget_def__()
      assert d.type == "DatePicker"

      assert Enum.map(d.props, &{&1.name, &1.type, &1.required, &1.default}) == [
               {:label, :string, true, nil},
               {:value, :string, false, ""},
               {:min, :string, false, nil},
               {:max, :string, false, nil},
               {:disabled, :boolean, false, false},
               {:field, :string, false, nil},
               {:error, :string, false, nil}
             ]

      assert d.events == %{on_change: %{name: :on_change, value: :string}}

      assert d.accessibility == %{
               decorative: false,
               role: :textbox,
               name: {:prop, :label},
               value: {:prop, :value},
               description: {:prop, :error},
               state: %{disabled: {:prop, :disabled}, invalid: {:present, :error}}
             }
    end

    test "none declares an action (2.1.4, ADR assumption)" do
      for module <- @modules do
        refute Enum.any?(module.__widget_def__().props, &(&1.name == :action)), inspect(module)
      end
    end

    test "core/0 has 47 modules, with Radio and the four new widgets before Form" do
      core = Widgets.core()
      assert length(core) == 60

      assert Enum.slice(core, 33, 7) ==
               [Widgets.Radio | @modules] ++ [Widgets.Form, Widgets.Theme]

      assert Enum.map(@modules, & &1.__widget_def__().type) ==
               ~w(Slider Dropdown DropdownItem DatePicker)
    end

    test "Widgets moduledoc lists each, points at the ADR and names R-031 to R-034" do
      {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(Widgets)

      for module <- @modules, do: assert(doc =~ inspect(module))
      assert doc =~ "docs/adr/R-027.md"
      assert doc =~ "R-031 to R-034"
      refute doc =~ "R-027 to R-034"
      refute doc =~ "R-028 to R-034"
    end

    test "each moduledoc has props, HTML and an Accessibility section" do
      for module <- @modules do
        {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(module)

        for part <- [
              "Props:",
              "HTMLRenderer",
              "## Accessibility",
              "4.1.2",
              "2.1.1",
              "2.1.4",
              "1.4.3",
              "docs/adr/R-027.md"
            ] do
          assert doc =~ part, "#{inspect(module)} #{part}"
        end
      end

      for module <- [Slider, Dropdown, DatePicker] do
        {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(module)
        assert doc =~ "Events:", inspect(module)
      end

      {:docs_v1, _, _, _, %{"en" => slider}, _, _} = Code.fetch_docs(Slider)
      assert slider =~ "no debounce"
      assert slider =~ "arrives as an integer"

      {:docs_v1, _, _, _, %{"en" => date}, _, _} = Code.fetch_docs(DatePicker)
      assert date =~ "Date.from_iso8601/1"
    end
  end

  describe "validate_tree/2" do
    test "fills the defaults for each given only its required props" do
      assert {:ok, %Widget{props: props}} =
               WidgetDef.validate_tree(input("Slider"), Widgets.core())

      assert props == %{label: "Volume", value: 0, min: 0, max: 100, step: 1, disabled: false}

      assert {:ok, %Widget{props: props, children: children}} =
               WidgetDef.validate_tree(input("Dropdown"), Widgets.core())

      assert props == %{label: "Size", disabled: false}

      assert [%Widget{props: %{label: "Small", value: "s", disabled: false}}, _] = children

      assert {:ok, %Widget{props: props}} =
               WidgetDef.validate_tree(input("DatePicker"), Widgets.core())

      assert props == %{label: "Start", value: "", disabled: false}

      assert Slider.validate_props(%{label: "Volume"}) ==
               {:ok, %{label: "Volume", value: 0, min: 0, max: 100, step: 1, disabled: false}}

      assert DatePicker.validate_props(%{label: "Start"}) ==
               {:ok, %{label: "Start", value: "", disabled: false}}
    end

    test "a missing label, or a missing item value, is :missing_required_prop" do
      for type <- @types ++ ["DropdownItem"] do
        props = if type == "DropdownItem", do: [value: "v"], else: []

        assert {:error, [%{reason: :missing_required_prop, prop: :label}]} =
                 WidgetDef.validate_tree(Widget.new(type, props), Widgets.core()),
               type
      end

      assert {:error, [%{reason: :missing_required_prop, prop: :value}]} =
               WidgetDef.validate_tree(Widget.new("DropdownItem", label: "S"), Widgets.core())
    end

    test "value: \"40\" on a Slider is :invalid_prop_value" do
      assert {:error, [%{reason: :invalid_prop_value, prop: :value}]} =
               WidgetDef.validate_tree(input("Slider", value: "40"), Widgets.core())
    end
  end

  describe "~LVN templates" do
    test "a Slider with numeric attributes" do
      assigns = %{}

      rendered = ~LVN"""
      <Slider id="v" label="Volume" value="40" min="0" max="100" on_change="vol" />
      """

      assert {:ok, %Widget{} = widget} = Template.to_widget(rendered, widgets: Widgets.core())
      assert widget.type == "Slider"
      assert widget.id == "v"
      assert widget.events == %{on_change: "vol"}
      assert widget.children == []
      assert %{label: "Volume", value: 40, min: 0, max: 100} = widget.props
    end

    test "a Dropdown with DropdownItem children" do
      assigns = %{}

      rendered = ~LVN"""
      <Dropdown id="size" label="Size" value="m" on_change="size"><DropdownItem label="Small" value="s" disabled /><DropdownItem label="Medium" value="m" /></Dropdown>
      """

      assert {:ok, %Widget{} = widget} = Template.to_widget(rendered, widgets: Widgets.core())
      assert widget.type == "Dropdown"
      assert widget.id == "size"
      assert widget.events == %{on_change: "size"}
      assert %{label: "Size", value: "m"} = widget.props

      assert [
               %Widget{
                 type: "DropdownItem",
                 props: %{label: "Small", value: "s", disabled: true}
               },
               %Widget{type: "DropdownItem", props: %{label: "Medium", value: "m"}}
             ] = Enum.filter(widget.children, &is_struct(&1, Widget))
    end

    test "a DatePicker with a date" do
      assigns = %{}

      rendered = ~LVN"""
      <DatePicker label="Start" value="2026-12-30" />
      """

      assert {:ok, %Widget{} = widget} = Template.to_widget(rendered, widgets: Widgets.core())
      assert widget.type == "DatePicker"
      assert %{label: "Start", value: "2026-12-30"} = widget.props
    end
  end

  describe "rendering" do
    @slider_label ~s(<label class="lvn-slider"><span class="lvn-slider__label">Volume</span>)

    test "Slider: default, value_text, and the visible value" do
      assert html!(input("Slider")) ==
               @slider_label <>
                 ~s(<input class="lvn-slider__input" type="range" min="0" max="100" step="1" value="0">) <>
                 ~s(<span class="lvn-slider__value" aria-hidden="true">0</span></label>)

      assert html!(input("Slider", id: "vol", value: 40, value_text: "40 %")) ==
               @slider_label <>
                 ~s(<input id="vol" class="lvn-slider__input" type="range" min="0" max="100" step="1" value="40" aria-valuetext="40 %">) <>
                 ~s(<span class="lvn-slider__value" aria-hidden="true">40 %</span></label>)

      assert html!(input("Slider", value: 0.5, min: 0, max: 1, step: 0.25)) ==
               @slider_label <>
                 ~s(<input class="lvn-slider__input" type="range" min="0" max="1" step="0.25" value="0.5">) <>
                 ~s(<span class="lvn-slider__value" aria-hidden="true">0.5</span></label>)
    end

    test "Slider: bound and disabled" do
      assert html!(bound("Slider", id: "vol", value: 40, value_text: "40 %")) ==
               ~s(<form class="lvn-slider__form" phx-submit="[]">) <>
                 @slider_label <>
                 ~s(<input id="vol" class="lvn-slider__input" type="range" name="value" min="0" max="100" step="1" value="40" aria-valuetext="40 %" phx-change="#{push("c", "vol")}">) <>
                 ~s(<span class="lvn-slider__value" aria-hidden="true">40 %</span></label></form>)

      assert html!(bound("Slider", id: "vol", value: 40, disabled: true)) ==
               ~s(<form class="lvn-slider__form">) <>
                 @slider_label <>
                 ~s(<input id="vol" class="lvn-slider__input" type="range" name="value" min="0" max="100" step="1" value="40" disabled>) <>
                 ~s(<span class="lvn-slider__value" aria-hidden="true">40</span></label></form>)

      assert html!(input("Slider", disabled: true)) =~ ~s(value="0" disabled>)
    end

    @dropdown_label ~s(<label class="lvn-dropdown"><span class="lvn-dropdown__label">Size</span>)

    test "Dropdown: placeholder with no value, chosen item, disabled item" do
      assert html!(input("Dropdown", placeholder: "Choose")) ==
               @dropdown_label <>
                 ~s(<select class="lvn-dropdown__select"><option value="" disabled selected>Choose</option>) <>
                 ~s(<option value="s">Small</option><option value="m">Medium</option></select></label>)

      assert html!(input("Dropdown")) =~
               ~s(<select class="lvn-dropdown__select"><option value="" disabled selected></option><option value="s">)

      tree =
        Widget.new("Dropdown", [label: "Size", value: "m"], [
          item("s", "Small", id: "size-s"),
          item("m", "Medium"),
          item("l", "Large", disabled: true)
        ])

      assert html!(tree) ==
               @dropdown_label <>
                 ~s(<select class="lvn-dropdown__select"><option id="size-s" value="s">Small</option>) <>
                 ~s(<option value="m" selected>Medium</option><option value="l" disabled>Large</option>) <>
                 ~s(</select></label>)
    end

    test "Dropdown: bound and disabled" do
      assert html!(bound("Dropdown", id: "size", value: "m")) ==
               ~s(<form class="lvn-dropdown__form" phx-submit="[]">) <>
                 @dropdown_label <>
                 ~s(<select id="size" class="lvn-dropdown__select" name="value" phx-change="#{push("c", "size")}">) <>
                 ~s(<option value="s">Small</option><option value="m" selected>Medium</option></select></label></form>)

      assert html!(bound("Dropdown", id: "size", value: "m", disabled: true)) ==
               ~s(<form class="lvn-dropdown__form">) <>
                 @dropdown_label <>
                 ~s(<select id="size" class="lvn-dropdown__select" name="value" disabled>) <>
                 ~s(<option value="s">Small</option><option value="m" selected>Medium</option></select></label></form>)
    end

    @date_label ~s(<label class="lvn-date-picker"><span class="lvn-date-picker__label">Start</span>)

    test "DatePicker: default, min/max, bound and disabled" do
      assert html!(input("DatePicker")) ==
               @date_label <>
                 ~s(<input class="lvn-date-picker__input" type="date" value=""></label>)

      assert html!(input("DatePicker", value: "2026-12-30", min: "2026-01-01", max: "2027-12-31")) ==
               @date_label <>
                 ~s(<input class="lvn-date-picker__input" type="date" min="2026-01-01" max="2027-12-31" value="2026-12-30"></label>)

      assert html!(bound("DatePicker", id: "start", value: "2026-12-30")) ==
               ~s(<form class="lvn-date-picker__form" phx-submit="[]">) <>
                 @date_label <>
                 ~s(<input id="start" class="lvn-date-picker__input" type="date" name="value" value="2026-12-30" phx-change="#{push("c", "start")}"></label></form>)

      assert html!(bound("DatePicker", id: "start", disabled: true)) ==
               ~s(<form class="lvn-date-picker__form">) <>
                 @date_label <>
                 ~s(<input id="start" class="lvn-date-picker__input" type="date" name="value" value="" disabled></label></form>)
    end

    test "disabled: no phx- anywhere, also not on the form" do
      for type <- @types do
        html = html!(bound(type, disabled: true))
        refute html =~ "phx-", type
        assert html =~ " disabled", type
      end
    end

    test "label, value, placeholder, item value, id and handler are escaped" do
      slider =
        html!(
          Widget.new("Slider",
            id: @evil,
            label: @evil,
            value_text: @evil,
            events: [on_change: @evil]
          )
        )

      dropdown =
        html!(
          Widget.new(
            "Dropdown",
            [id: @evil, label: @evil, placeholder: @evil, events: [on_change: @evil]],
            [item(@evil, @evil)]
          )
        )

      chosen = html!(Widget.new("Dropdown", [label: "Size", value: @evil], [item(@evil, @evil)]))

      date =
        html!(Widget.new("DatePicker", id: @evil, label: @evil, events: [on_change: @evil]))

      for html <- [slider, dropdown, chosen, date] do
        refute html =~ @evil
      end

      assert slider =~ ~s(id="#{@evil_escaped}")
      assert slider =~ ~s(<span class="lvn-slider__label">#{@evil_escaped}</span>)
      assert slider =~ ~s(aria-valuetext="#{@evil_escaped}")
      assert slider =~ ~s(aria-hidden="true">#{@evil_escaped}</span>)
      assert slider =~ ~s(phx-change="#{push(@evil, @evil)}")

      assert dropdown =~ ~s(<select id="#{@evil_escaped}")
      assert dropdown =~ ~s(<option value="" disabled selected>#{@evil_escaped}</option>)
      assert dropdown =~ ~s(<option value="#{@evil_escaped}">#{@evil_escaped}</option>)
      assert dropdown =~ ~s(phx-change="#{push(@evil, @evil)}")
      assert chosen =~ ~s(<option value="#{@evil_escaped}" selected>#{@evil_escaped}</option>)

      assert date =~ ~s(id="#{@evil_escaped}")
      assert date =~ ~s(<span class="lvn-date-picker__label">#{@evil_escaped}</span>)
      assert date =~ ~s(phx-change="#{push(@evil, @evil)}")

      # The escaped push command decodes back to the handler and the id.
      [click] = date |> Floki.parse_fragment!() |> Floki.attribute("input", "phx-change")

      assert Jason.decode!(click) == [
               [
                 "push",
                 %{
                   "event" => @evil,
                   "value" => %{"lvn_event" => "on_change", "lvn_widget" => @evil}
                 }
               ]
             ]
    end

    test "a valid tree of all three renders without errors" do
      tree =
        Widget.new("Column", [], [
          bound("Slider", id: "a", value: 40),
          bound("Dropdown", id: "b", value: "s"),
          bound("DatePicker", id: "c", value: "2026-12-30", min: "2026-01-01")
        ])

      assert {:ok, _state} = HTMLRenderer.render(tree, [])
    end
  end

  describe "render errors" do
    test "a blank label is :blank_label on each, and on a DropdownItem" do
      for type <- @types do
        assert [%{reason: :blank_label, prop: :label, field: :props, path: []}] =
                 errors!(input(type, label: " ")),
               type
      end

      tree = Widget.new("Dropdown", [label: "Size"], [item("s", " ")])

      assert [%{reason: :blank_label, prop: :label, path: [0], message: message}] =
               errors!(tree)

      assert message =~ "DropdownItem"
    end

    test "any child of a Slider or DatePicker is :children_not_allowed" do
      for type <- ["Slider", "DatePicker"] do
        tree = Widget.new(type, [label: "L"], ["x"])
        assert [%{reason: :children_not_allowed, field: :children, path: []}] = errors!(tree)
      end
    end

    test "a bound event without an id is :missing_id" do
      for type <- @types do
        assert [%{reason: :missing_id, field: :events, path: []}] =
                 errors!(input(type, events: [on_change: "c"])),
               type
      end
    end

    test "each, bound or not, inside a ListView item bound to on_select is :nested_interactive" do
      for type <- @types, widget <- [input(type), bound(type)] do
        list =
          Widget.new(
            "ListView",
            [id: "l", label: "L", events: [on_select: "pick"]],
            [Widget.new("Row", [id: "i1"], [widget])]
          )

        assert Enum.any?(
                 errors!(list),
                 &match?(%{reason: :nested_interactive, path: [0, 0]}, &1)
               ),
               type
      end
    end

    test "Slider: min >= max and step <= 0 are :invalid_range; value outside is :out_of_range" do
      assert [{:invalid_range, [], :props, :max}] =
               Enum.map(errors!(input("Slider", min: 10, max: 10)), &summary/1)

      assert [{:invalid_range, [], :props, :max}] =
               Enum.map(errors!(input("Slider", min: 10, max: 5, value: 7)), &summary/1)

      assert [{:invalid_range, [], :props, :step}] =
               Enum.map(errors!(input("Slider", step: 0)), &summary/1)

      assert [{:invalid_range, [], :props, :step}] =
               Enum.map(errors!(input("Slider", step: -1)), &summary/1)

      for value <- [-1, 101, 100.5] do
        assert [{:out_of_range, [], :props, :value}] =
                 Enum.map(errors!(input("Slider", value: value)), &summary/1),
               inspect(value)
      end

      assert {:ok, _} = HTMLRenderer.render(input("Slider", value: 100), [])
      assert {:ok, _} = HTMLRenderer.render(input("Slider", value: 0), [])
    end

    test "Dropdown: bad children, no items, duplicate values and an unknown value" do
      tree =
        Widget.new("Dropdown", [label: "Size"], [
          item("s", "Small"),
          "text",
          Widget.new("Text", [], ["x"]),
          item("s", "Small again")
        ])

      assert Enum.map(errors!(tree), &summary/1) == [
               {:invalid_dropdown_child, [1], :children, nil},
               {:invalid_dropdown_child, [2], :children, nil},
               {:duplicate_item_value, [3], :props, :value}
             ]

      assert %{first_path: [0]} =
               Enum.find(errors!(tree), &(&1.reason == :duplicate_item_value))

      assert [{:empty_dropdown, [], :children, nil}] =
               Enum.map(errors!(Widget.new("Dropdown", [label: "Size"], [])), &summary/1)

      assert [{:unknown_value, [], :props, :value}] =
               Enum.map(errors!(input("Dropdown", value: "xl")), &summary/1)
    end

    test "a DropdownItem outside a Dropdown is :not_in_dropdown" do
      assert [{:not_in_dropdown, [], :type, nil}] =
               Enum.map(errors!(item("s", "Small")), &summary/1)

      assert [{:not_in_dropdown, [0], :type, nil}] =
               Enum.map(errors!(Widget.new("Column", [], [item("s", "Small")])), &summary/1)
    end

    test "DatePicker: :invalid_date, :invalid_range and :out_of_range" do
      for {prop, extra} <- [
            value: [value: "2026-13-01"],
            min: [min: "tomorrow"],
            max: [max: "2026-02-30"]
          ] do
        assert [{:invalid_date, [], :props, ^prop}] =
                 Enum.map(errors!(input("DatePicker", extra)), &summary/1)
      end

      assert [{:invalid_range, [], :props, :max}] =
               Enum.map(
                 errors!(input("DatePicker", min: "2027-01-01", max: "2026-01-01")),
                 &summary/1
               )

      for extra <- [
            [value: "2025-12-31", min: "2026-01-01"],
            [value: "2028-01-01", max: "2027-12-31"]
          ] do
        assert [{:out_of_range, [], :props, :value}] =
                 Enum.map(errors!(input("DatePicker", extra)), &summary/1)
      end

      assert {:ok, _} =
               HTMLRenderer.render(
                 input("DatePicker", value: "", min: "2026-01-01", max: "2026-01-01"),
                 []
               )

      assert {:ok, _} =
               HTMLRenderer.render(
                 input("DatePicker", value: "2026-01-01", min: "2026-01-01", max: "2026-01-01"),
                 []
               )
    end

    test "the single code base check: no platform branch in the widget modules" do
      for module <- @modules do
        source = File.read!(module.__info__(:compile)[:source] |> to_string())

        for platform <- [":web", ":ios", ":android", ":desktop", ":macos", ":windows", ":linux"] do
          refute source =~ platform, "#{inspect(module)} #{platform}"
        end
      end
    end
  end

  describe "keyboard and focus (2.1.1, 2.1.2, 2.4.3)" do
    test "no tabindex, key, pointer, touch, role or ARIA value attributes" do
      for type <- @types, widget <- [input(type), bound(type), bound(type, disabled: true)] do
        html = html!(widget)
        names = attribute_names(html)

        for forbidden <- ~w(tabindex phx-keydown phx-keyup phx-key role aria-label
                            aria-valuenow aria-valuemin aria-valuemax aria-disabled
                            aria-selected) do
          refute forbidden in names, "#{type} #{forbidden}"
        end

        refute html =~ "pointer", type
        refute html =~ "touch", type
        refute html =~ "phx-mousedown", type
      end
    end

    test "each control is a native element inside a <label> whose text is the label (1.3.1, 2.5.3)" do
      for {type, tag} <- [
            {"Slider", ~s(input[type="range"])},
            {"Dropdown", "select"},
            {"DatePicker", ~s(input[type="date"])}
          ] do
        html = html!(bound(type, label: "Pick one"))
        doc = Floki.parse_fragment!(html)
        assert [_] = Floki.find(doc, "label " <> tag), type
        assert label_name(html) == "Pick one", type
      end
    end

    test "a Row of all three renders the focusable elements in tree order (2.4.3)" do
      tree =
        Widget.new("Row", [], [
          bound("DatePicker", id: "c"),
          bound("Slider", id: "a"),
          bound("Dropdown", id: "b")
        ])

      ids =
        html!(tree)
        |> Floki.parse_fragment!()
        |> Floki.find("input, select")
        |> Enum.flat_map(&Floki.attribute(&1, "id"))

      assert ids == ["c", "a", "b"]
    end
  end

  describe "hotkeys (2.1.4)" do
    test "a Dropdown or DatePicker in the tree makes Ctrl+A on :web a :hotkey_conflict" do
      keymap = keymap!([[id: :act, label: "Act", hotkeys: %{web: "Ctrl+A"}]])

      for type <- ["Dropdown", "DatePicker"] do
        tree = Widget.new("Column", [], [input(type, id: "x")])

        assert [%{reason: :hotkey_conflict, message: message}] =
                 accessibility_problems(state(tree), keymap: keymap),
               type

        assert message =~ ":web hotkey Control+A"
      end
    end
  end

  describe "accessibility" do
    test "assert_widget/2 reports role, name, value and state (4.1.2)" do
      tree =
        Widget.new("Column", [], [
          input("Slider", id: "s", value: 40),
          input("Slider", id: "sd", value: 2.5, step: 0.5, disabled: true),
          Widget.new("Dropdown", [id: "d", label: "Size", value: "m"], [
            item("s", "Small", id: "i-s", disabled: true),
            item("m", "Medium", id: "i-m")
          ]),
          input("Dropdown", id: "dd", disabled: true),
          input("DatePicker", id: "p", value: "2026-12-30"),
          input("DatePicker", id: "pd", disabled: true)
        ])

      state = state(tree)

      assert_widget(state,
        id: "s",
        role: :slider,
        name: "Volume",
        value: 40,
        state: [disabled: false]
      )

      assert_widget(state,
        id: "sd",
        role: :slider,
        name: "Volume",
        value: 2.5,
        state: [disabled: true]
      )

      assert_widget(state,
        id: "d",
        role: :combobox,
        name: "Size",
        value: "m",
        state: [disabled: false]
      )

      assert_widget(state,
        id: "dd",
        role: :combobox,
        name: "Size",
        value: nil,
        state: [disabled: true]
      )

      assert_widget(state, id: "i-s", role: :option, name: "Small", state: [disabled: true])
      assert_widget(state, id: "i-m", role: :option, name: "Medium", state: [disabled: false])

      assert_widget(state,
        id: "p",
        role: :textbox,
        name: "Start",
        value: "2026-12-30",
        state: [disabled: false]
      )

      assert_widget(state,
        id: "pd",
        role: :textbox,
        name: "Start",
        value: "",
        state: [disabled: true]
      )
    end

    test "value_text is aria-valuetext and the visible value, which is aria-hidden (1.3.1, 4.1.2)" do
      html = html!(input("Slider", value: 40, value_text: "40 percent"))
      doc = Floki.parse_fragment!(html)

      assert Floki.attribute(doc, "input", "aria-valuetext") == ["40 percent"]
      assert [span] = Floki.find(doc, ".lvn-slider__value")
      assert Floki.text(span) == "40 percent"
      assert Floki.attribute(span, "aria-hidden") == ["true"]
      assert label_name(html) == "Volume"

      without = html!(input("Slider", value: 40))
      refute without =~ "aria-valuetext"
      assert without =~ ~s(aria-hidden="true">40</span>)
    end

    test "a label of \" \" is :missing_name for each widget and for a DropdownItem" do
      for type <- @types do
        tree = Widget.new("Column", [], [input(type, id: "x", label: " ")])

        assert Enum.any?(
                 accessibility_problems(state(tree)),
                 &match?(%{reason: :missing_name, id: "x"}, &1)
               ),
               type
      end

      tree =
        Widget.new("Column", [], [
          Widget.new("Dropdown", [label: "Size"], [item("s", " ", id: "blank")])
        ])

      assert Enum.any?(
               accessibility_problems(state(tree)),
               &match?(%{reason: :missing_name, id: "blank"}, &1)
             )
    end

    test "bound on_change is never :pointer_only (2.1.1, 2.5.1)" do
      tree = Widget.new("Column", [], Enum.map(@types, &bound(&1, id: "#{&1}")))
      problems = accessibility_problems(state(tree))
      refute Enum.any?(problems, &(&1.reason == :pointer_only))
      assert problems == []
    end
  end

  describe "events through a UI App" do
    setup do
      conn =
        build_conn()
        |> Plug.Test.init_test_session(%{})
        |> Plug.Conn.put_req_header("accept", "text/html")

      {:ok, view, _html} = live_isolated(conn, ChoiceInputsAppLive)
      send(view.pid, {:observe, self()})
      _ = render(view)
      {:ok, view: view}
    end

    defp doc(view), do: Floki.parse_fragment!(render(view))

    defp ids(view),
      do: doc(view) |> Floki.find("[id]") |> Enum.flat_map(&Floki.attribute(&1, "id"))

    test "set_value/3 on a slider delivers on_change with the number", %{view: view} do
      before = ids(view)
      set_value(view, "volume", 70)

      assert_receive {:lvn_event, "volume",
                      %Event{
                        event: :on_change,
                        widget_id: "volume",
                        widget_type: "Slider",
                        value: 70
                      }}

      assert_widget(view, id: "volume", value: 70)
      assert Floki.attribute(doc(view), "#volume", "value") == ["70"]
      assert Floki.attribute(doc(view), "#volume", "aria-valuetext") == ["70 %"]
      assert ids(view) == before
    end

    test "a fractional step delivers a float", %{view: view} do
      set_value(view, "ratio", 0.75)

      assert_receive {:lvn_event, "ratio",
                      %Event{event: :on_change, widget_type: "Slider", value: value}}

      assert value === 0.75
      assert_widget(view, id: "ratio", value: 0.75)
    end

    test "set_value/3 on a dropdown delivers on_change and selects the option", %{view: view} do
      before = ids(view)
      set_value(view, "size", "l")

      assert_receive {:lvn_event, "size",
                      %Event{
                        event: :on_change,
                        widget_id: "size",
                        widget_type: "Dropdown",
                        value: "l"
                      }}

      assert_widget(view, id: "size", value: "l")
      selected = doc(view) |> Floki.find("#size option[selected]") |> Floki.attribute("value")
      assert selected == ["l"]
      assert ids(view) == before
    end

    test "enter_text/3 on a DatePicker delivers on_change with the date", %{view: view} do
      before = ids(view)
      enter_text(view, "start", "2027-01-15")

      assert_receive {:lvn_event, "start",
                      %Event{
                        event: :on_change,
                        widget_id: "start",
                        widget_type: "DatePicker",
                        value: "2027-01-15"
                      }}

      assert_widget(view, id: "start", value: "2027-01-15")
      assert Floki.attribute(doc(view), "#start", "value") == ["2027-01-15"]
      assert ids(view) == before
    end

    test "render_change/2 on each rendered control delivers the same event as the helper", %{
      view: view
    } do
      for {id, helper, raw} <- [
            {"volume", fn -> set_value(view, "volume", 30) end, "30"},
            {"size", fn -> set_value(view, "size", "m") end, "m"},
            {"start", fn -> enter_text(view, "start", "2027-02-01") end, "2027-02-01"}
          ] do
        before = ids(view)
        helper.()
        assert_receive {:lvn_event, handler, %Event{} = by_helper}

        view |> element(~s([id="#{id}"])) |> render_change(%{"value" => raw})
        assert_receive {:lvn_event, ^handler, ^by_helper}
        assert ids(view) == before, id
      end
    end

    test "disabling a control keeps its element and drops its phx-*", %{view: view} do
      before = ids(view)

      for id <- ~w(volume size start) do
        send(view.pid, {:disable, id})
        assert [{_tag, attrs, _}] = Floki.find(doc(view), "##{id}")
        assert List.keymember?(attrs, "disabled", 0), id
        refute Enum.any?(attrs, fn {name, _} -> String.starts_with?(name, "phx-") end), id
        assert ids(view) == before
      end
    end

    test "the app passes assert_accessible/1, enabled and disabled", %{view: view} do
      assert accessibility_problems(view) == []
      assert_accessible(view)

      send(view.pid, {:disable_all})
      _ = render(view)
      assert_widget(view, id: "volume", state: [disabled: true])
      assert_accessible(view)

      send(view.pid, {:enable_all})
      assert_accessible(view)
    end
  end
end
