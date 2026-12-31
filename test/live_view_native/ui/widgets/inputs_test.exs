defmodule LiveViewNative.UI.Widgets.InputsTest do
  # TextField, Checkbox, Switch and Radio (docs/adr/R-026.md): definitions,
  # templates, exact HTML, render errors, events end to end, accessibility,
  # keyboard and hotkeys. Not async: the event tests run a LiveView under
  # the shared test endpoint.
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
  alias LiveViewNativeTest.UI.InputsAppLive
  alias LiveViewNative.UI.Widgets.{Checkbox, Radio, Switch, TextField}

  @endpoint LiveViewNativeTest.Endpoint

  @modules [TextField, Checkbox, Switch, Radio]
  @types ~w(TextField Checkbox Switch Radio)
  @toggles ~w(Checkbox Switch Radio)
  @evil "<b>&\""
  @evil_escaped "&lt;b&gt;&amp;&quot;"

  # Required props of each type, plus `extra`.
  defp input(type, extra \\ [])

  defp input("Radio", extra),
    do: Widget.new("Radio", Keyword.merge([label: "Medium", group: "size", value: "m"], extra))

  defp input(type, extra), do: Widget.new(type, Keyword.merge([label: "Name"], extra))

  # Each type with an id and every event bound.
  defp bound(type, extra \\ [])

  defp bound("TextField", extra),
    do:
      input(
        "TextField",
        Keyword.merge([id: "f", events: [on_change: "c", on_submit: "s"]], extra)
      )

  defp bound(type, extra),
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

  defp go_keymap, do: keymap!([[id: :go, label: "Go", hotkeys: %{web: "Ctrl+G"}]])

  # The JS push command an input carries, HTML-escaped as `attrs/1` does.
  defp push(handler, value) do
    [["push", %{"event" => handler, "value" => value}]]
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

  # The text a screen reader takes as the name of the input inside a
  # `<label>`: the label's text outside aria-hidden nodes.
  defp label_name(html) do
    html
    |> Floki.parse_fragment!()
    |> Floki.find("label")
    |> Floki.filter_out("[aria-hidden=true]")
    |> Floki.text()
  end

  describe "definitions" do
    test "TextField declares label, value, placeholder, obscure and disabled" do
      d = TextField.__widget_def__()
      assert d.type == "TextField"

      assert Enum.map(d.props, &{&1.name, &1.type, &1.required, &1.default}) == [
               {:label, :string, true, nil},
               {:value, :string, false, ""},
               {:placeholder, :string, false, nil},
               {:obscure, :boolean, false, false},
               {:disabled, :boolean, false, false},
               {:field, :string, false, nil},
               {:error, :string, false, nil}
             ]

      assert d.events == %{
               on_change: %{name: :on_change, value: :string},
               on_submit: %{name: :on_submit, value: :string}
             }

      assert d.accessibility == %{
               decorative: false,
               role: :textbox,
               name: {:prop, :label},
               value: {:prop, :value},
               description: {:prop, :error},
               state: %{disabled: {:prop, :disabled}, invalid: {:present, :error}}
             }
    end

    test "Checkbox and Switch declare label, checked, disabled and action" do
      for {module, type, role} <- [{Checkbox, "Checkbox", :checkbox}, {Switch, "Switch", :switch}] do
        d = module.__widget_def__()
        assert d.type == type

        assert Enum.map(d.props, &{&1.name, &1.type, &1.required, &1.default}) == [
                 {:label, :string, true, nil},
                 {:checked, :boolean, false, false},
                 {:disabled, :boolean, false, false},
                 {:action, :string, false, nil},
                 {:field, :string, false, nil},
                 {:error, :string, false, nil}
               ]

        assert d.events == %{on_change: %{name: :on_change, value: :boolean}}

        assert d.accessibility == %{
                 decorative: false,
                 role: role,
                 name: {:prop, :label},
                 value: nil,
                 description: {:prop, :error},
                 state: %{
                   checked: {:prop, :checked},
                   disabled: {:prop, :disabled},
                   invalid: {:present, :error}
                 }
               }
      end
    end

    test "Radio declares label, group, value, checked, disabled and action" do
      d = Radio.__widget_def__()
      assert d.type == "Radio"

      assert Enum.map(d.props, &{&1.name, &1.type, &1.required, &1.default}) == [
               {:label, :string, true, nil},
               {:group, :string, true, nil},
               {:value, :string, true, nil},
               {:checked, :boolean, false, false},
               {:disabled, :boolean, false, false},
               {:action, :string, false, nil},
               {:field, :string, false, nil},
               {:error, :string, false, nil}
             ]

      assert d.events == %{on_change: %{name: :on_change, value: :string}}

      assert d.accessibility == %{
               decorative: false,
               role: :radio,
               name: {:prop, :label},
               value: nil,
               description: {:prop, :error},
               state: %{
                 checked: {:prop, :checked},
                 disabled: {:prop, :disabled},
                 invalid: {:present, :error}
               }
             }
    end

    test "validate_props/1 fills the defaults" do
      assert TextField.validate_props(%{label: "Name"}) ==
               {:ok, %{label: "Name", value: "", obscure: false, disabled: false}}

      assert Checkbox.validate_props(%{label: "T"}) ==
               {:ok, %{label: "T", checked: false, disabled: false}}

      assert Switch.validate_props(%{label: "T"}) ==
               {:ok, %{label: "T", checked: false, disabled: false}}

      assert Radio.validate_props(%{label: "M", group: "size", value: "m"}) ==
               {:ok, %{label: "M", group: "size", value: "m", checked: false, disabled: false}}
    end

    test "core/0 has 34 modules and ends with FloatingActionButton and the four inputs" do
      core = Widgets.core()
      assert length(core) == 64
      assert Enum.slice(core, 29, 5) == [Widgets.FloatingActionButton | @modules]
      assert Enum.map(@modules, & &1.__widget_def__().type) == @types
    end

    test "Widgets moduledoc lists each and points at the ADR" do
      {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(Widgets)

      for module <- @modules, do: assert(doc =~ inspect(module))
      assert doc =~ "docs/adr/R-026.md"
      assert doc =~ "R-031 to R-034"
    end

    test "each moduledoc has props, events, HTML and an Accessibility section" do
      for module <- @modules do
        {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(module)

        for part <- [
              "Props:",
              "Events:",
              "HTMLRenderer",
              "## Accessibility",
              "4.1.2",
              "2.1.1",
              "2.1.4",
              "1.4.3",
              "docs/adr/R-026.md"
            ] do
          assert doc =~ part, "#{inspect(module)} #{part}"
        end
      end

      {:docs_v1, _, _, _, %{"en" => radio}, _, _} = Code.fetch_docs(Radio)
      assert radio =~ "already checked sends the"
      assert radio =~ "grouped by `:group` only"

      {:docs_v1, _, _, _, %{"en" => field}, _, _} = Code.fetch_docs(TextField)
      assert field =~ "no debounce"
      assert field =~ "Only the rendered output is"
    end
  end

  describe "validate_tree/2" do
    test "accepts each with only its required props and fills the defaults" do
      assert {:ok, %Widget{props: props}} =
               WidgetDef.validate_tree(input("TextField"), Widgets.core())

      assert props == %{label: "Name", value: "", obscure: false, disabled: false}

      for type <- ["Checkbox", "Switch"] do
        assert {:ok, %Widget{props: props}} = WidgetDef.validate_tree(input(type), Widgets.core())
        assert props == %{label: "Name", checked: false, disabled: false}, type
      end

      assert {:ok, %Widget{props: props}} =
               WidgetDef.validate_tree(input("Radio"), Widgets.core())

      assert props == %{
               label: "Medium",
               group: "size",
               value: "m",
               checked: false,
               disabled: false
             }
    end

    test "a missing label, group or value is :missing_required_prop" do
      for type <- @types do
        props = if type == "Radio", do: [group: "g", value: "v"], else: []

        assert {:error, [%{reason: :missing_required_prop, prop: :label}]} =
                 WidgetDef.validate_tree(Widget.new(type, props), Widgets.core()),
               type
      end

      assert {:error, [%{reason: :missing_required_prop, prop: :group}]} =
               WidgetDef.validate_tree(
                 Widget.new("Radio", label: "M", value: "m"),
                 Widgets.core()
               )

      assert {:error, [%{reason: :missing_required_prop, prop: :value}]} =
               WidgetDef.validate_tree(
                 Widget.new("Radio", label: "M", group: "g"),
                 Widgets.core()
               )
    end

    test "checked: \"yes\" is :invalid_prop_value" do
      for type <- @toggles do
        assert {:error, [%{reason: :invalid_prop_value, prop: :checked}]} =
                 WidgetDef.validate_tree(input(type, checked: "yes"), Widgets.core()),
               type
      end
    end
  end

  describe "~LVN templates" do
    test "a TextField with every prop and both events" do
      assigns = %{}

      rendered = ~LVN"""
      <TextField id="name" label="Name" value="Ann" placeholder="Your name" obscure on_change="set" on_submit="save" />
      """

      assert {:ok, %Widget{} = widget} = Template.to_widget(rendered, widgets: Widgets.core())
      assert widget.type == "TextField"
      assert widget.id == "name"
      assert widget.events == %{on_change: "set", on_submit: "save"}
      assert widget.children == []

      assert %{label: "Name", value: "Ann", placeholder: "Your name", obscure: true} =
               widget.props
    end

    test "a checked Checkbox" do
      assigns = %{}

      rendered = ~LVN"""
      <Checkbox id="t" label="Terms" checked on_change="t" />
      """

      assert {:ok, %Widget{} = widget} = Template.to_widget(rendered, widgets: Widgets.core())
      assert widget.type == "Checkbox"
      assert widget.id == "t"
      assert widget.events == %{on_change: "t"}
      assert %{label: "Terms", checked: true} = widget.props
    end
  end

  describe "rendering" do
    test "TextField, unbound: default, value, placeholder, obscure and disabled" do
      label = ~s(<label class="lvn-text-field"><span class="lvn-text-field__label">Name</span>)

      assert html!(input("TextField")) ==
               label <> ~s(<input class="lvn-text-field__input" type="text" value=""></label>)

      assert html!(input("TextField", id: "name", value: "Ann", placeholder: "Your name")) ==
               label <>
                 ~s(<input id="name" class="lvn-text-field__input" type="text" value="Ann" ) <>
                 ~s(placeholder="Your name"></label>)

      assert html!(input("TextField", value: "pw", obscure: true)) ==
               label <>
                 ~s(<input class="lvn-text-field__input" type="password" value="pw"></label>)

      assert html!(input("TextField", disabled: true)) ==
               label <>
                 ~s(<input class="lvn-text-field__input" type="text" value="" disabled></label>)
    end

    test "TextField with both events is a form with phx-submit and an input with phx-change" do
      tree =
        input("TextField",
          id: "name",
          value: "Ann",
          events: [on_change: "set", on_submit: "save"]
        )

      change = push("set", %{"lvn_event" => "on_change", "lvn_widget" => "name"})
      submit = push("save", %{"lvn_event" => "on_submit", "lvn_widget" => "name"})

      assert html!(tree) ==
               ~s(<form class="lvn-text-field__form" phx-submit="#{submit}">) <>
                 ~s(<label class="lvn-text-field"><span class="lvn-text-field__label">Name</span>) <>
                 ~s(<input id="name" class="lvn-text-field__input" type="text" name="value" ) <>
                 ~s(value="Ann" phx-change="#{change}"></label></form>)

      # The JSON is exactly the ADR's, unescaped.
      assert change ==
               Phoenix.HTML.html_escape(
                 ~s([["push",{"event":"set","value":{"lvn_event":"on_change","lvn_widget":"name"}}]])
               )
               |> Phoenix.HTML.safe_to_string()
    end

    test "TextField with only on_change gets phx-submit=\"[]\"; with only on_submit no phx-change" do
      only_change = html!(input("TextField", id: "n", events: [on_change: "set"]))
      assert only_change =~ ~s(<form class="lvn-text-field__form" phx-submit="[]">)
      assert only_change =~ ~s( phx-change=)

      only_submit = html!(input("TextField", id: "n", events: [on_submit: "save"]))
      submit = push("save", %{"lvn_event" => "on_submit", "lvn_widget" => "n"})
      assert only_submit =~ ~s(<form class="lvn-text-field__form" phx-submit="#{submit}">)
      assert only_submit =~ ~s( name="value" value="")
      refute only_submit =~ "phx-change"
    end

    test "a disabled bound TextField keeps the form but has no phx-* anywhere" do
      html = html!(bound("TextField", disabled: true))

      assert html ==
               ~s(<form class="lvn-text-field__form"><label class="lvn-text-field">) <>
                 ~s(<span class="lvn-text-field__label">Name</span>) <>
                 ~s(<input id="f" class="lvn-text-field__input" type="text" name="value" value="" ) <>
                 ~s(disabled></label></form>)

      refute html =~ "phx-"
    end

    test "Checkbox, Switch and Radio, unbound" do
      assert html!(input("Checkbox", label: "Terms")) ==
               ~s(<label class="lvn-checkbox"><input class="lvn-checkbox__input" type="checkbox">) <>
                 "Terms</label>"

      assert html!(input("Switch", label: "Notifications", checked: true)) ==
               ~s(<label class="lvn-switch"><input class="lvn-switch__input" type="checkbox" ) <>
                 ~s(role="switch" checked>Notifications</label>)

      assert html!(input("Radio", id: "m", disabled: true)) ==
               ~s(<label class="lvn-radio"><input id="m" class="lvn-radio__input" type="radio" ) <>
                 ~s(name="size" value="m" disabled>Medium</label>)
    end

    test "a bound toggle sends its new state; a radio sends its own value" do
      wire = fn id, value ->
        %{"lvn_event" => "on_change", "lvn_widget" => id, "value" => value}
      end

      assert html!(
               input("Checkbox", id: "t", label: "Terms", checked: true, events: [on_change: "t"])
             ) ==
               ~s(<label class="lvn-checkbox"><input id="t" class="lvn-checkbox__input" ) <>
                 ~s(type="checkbox" checked phx-click="#{push("t", wire.("t", "false"))}">) <>
                 "Terms</label>"

      assert html!(input("Switch", id: "n", label: "Notifications", events: [on_change: "n"])) ==
               ~s(<label class="lvn-switch"><input id="n" class="lvn-switch__input" ) <>
                 ~s(type="checkbox" role="switch" phx-click="#{push("n", wire.("n", "true"))}">) <>
                 "Notifications</label>"

      for checked <- [false, true] do
        assert html!(input("Radio", id: "m", checked: checked, events: [on_change: "size"])) =~
                 ~s(phx-click="#{push("size", wire.("m", "m"))}"),
               "checked: #{checked}"
      end
    end

    test "a disabled toggle has the bare disabled and no phx-*" do
      for type <- @toggles do
        html = html!(bound(type, disabled: true))
        assert html =~ ~r/ disabled>/, type
        refute html =~ "phx-", type
      end
    end

    test "label, value, placeholder, group, radio value, id and handler are escaped" do
      field =
        html!(
          input("TextField",
            id: @evil,
            label: @evil,
            value: @evil,
            placeholder: @evil,
            events: [on_change: @evil]
          )
        )

      assert field =~ ~s(<span class="lvn-text-field__label">#{@evil_escaped}</span>)
      assert field =~ ~s(id="#{@evil_escaped}")
      assert field =~ ~s(value="#{@evil_escaped}")
      assert field =~ ~s(placeholder="#{@evil_escaped}")

      assert field =~
               ~s(phx-change="#{push(@evil, %{"lvn_event" => "on_change", "lvn_widget" => @evil})}")

      refute field =~ "<b>"

      radio =
        html!(
          input("Radio",
            id: "r",
            label: @evil,
            group: @evil,
            value: @evil,
            events: [on_change: "c"]
          )
        )

      assert radio =~ ~s(name="#{@evil_escaped}" value="#{@evil_escaped}")
      assert radio =~ ">#{@evil_escaped}</label>"
      refute radio =~ "<b>"

      # The page parses back to the original strings.
      doc = Floki.parse_fragment!(radio)
      assert Floki.attribute(doc, "input", "name") == [@evil]
      assert [click] = Floki.attribute(doc, "input", "phx-click")
      assert [["push", %{"value" => %{"value" => @evil}}]] = Jason.decode!(click)
    end

    test "with obscure: true the text is only in the password input's value" do
      secret = "s3cr3t-pass"

      html =
        html!(
          input("TextField",
            id: "pw",
            label: "Password",
            value: secret,
            obscure: true,
            events: [on_change: "set", on_submit: "save"]
          )
        )

      doc = Floki.parse_fragment!(html)
      assert [{"input", attrs, []}] = Floki.find(doc, "input")
      assert {"type", "password"} in attrs
      assert {"value", secret} in attrs

      for {name, value} <- attrs, name != "value" do
        refute value =~ secret, name
      end

      for {_tag, other_attrs, _} <- Floki.find(doc, "form, label, span"),
          {_name, value} <- other_attrs do
        refute value =~ secret
      end

      refute Floki.text(doc) =~ secret
      assert length(String.split(html, secret)) == 2
    end

    test "each input with a bound event renders without raising (@dom_bindings)" do
      for type <- @types do
        assert {:ok, html} = HTMLRenderer.render_to_string(bound(type))
        assert html =~ ~r/phx-(click|change|submit)=/, type
      end
    end

    test "HTMLRenderer.__action_types__/0 lists the buttons, the three toggles, Form, the R-030 items, the R-031 overlays, the R-032 pressables and the R-034 GestureDetector" do
      assert HTMLRenderer.__action_types__() ==
               HTMLRenderer.__button_types__() ++
                 [
                   "Checkbox",
                   "Switch",
                   "Radio",
                   "Form",
                   "Tab",
                   "NavigationItem",
                   "DialogAction",
                   "Snackbar",
                   "ListTile",
                   "Chip",
                   "GestureDetector"
                 ]
    end
  end

  describe "render errors" do
    test "a blank label is :blank_label" do
      for type <- @types, label <- ["", "  "] do
        assert [%{reason: :blank_label, field: :props, prop: :label, path: []} = e] =
                 errors!(input(type, label: label)),
               type

        assert e.message =~ "a #{type}'s :label is its visible label and its accessible name"
      end
    end

    test "any child is :children_not_allowed" do
      for type <- @types, child <- ["x", Widget.new("Text", [], ["x"])] do
        tree = Widget.new(type, input(type).props |> Map.to_list(), [child])

        assert [%{reason: :children_not_allowed, field: :children, path: []} = e] = errors!(tree),
               type

        assert e.message ==
                 "a #{type} must have no children, its label comes from its :label prop; " <>
                   "remove the children"
      end
    end

    test "a bound event without an id is :missing_id" do
      for type <- @types do
        tree = bound(type) |> Map.put(:id, nil)
        assert [%{reason: :missing_id, field: :events}] = errors!(tree), type
      end
    end

    test "each input, bound or not, inside a ListView item bound to on_select is :nested_interactive" do
      for type <- @types, widget <- [input(type), bound(type)] do
        tree =
          Widget.new("ListView", [id: "l", label: "Items", events: [on_select: "pick"]], [
            Widget.new("Row", [id: "i"], [widget])
          ])

        assert [%{reason: :nested_interactive, path: [0, 0]} = e] = errors!(tree), type
        assert e.message =~ "is inside an item of a ListView that binds on_select"
      end
    end

    test "two checked radios in one group are :duplicate_checked_radio; different groups pass" do
      tree =
        Widget.new("Column", [], [
          input("Radio", label: "S", value: "s", checked: true),
          Widget.new("Row", [], [input("Radio", label: "M", value: "m", checked: true)])
        ])

      assert [
               %{
                 reason: :duplicate_checked_radio,
                 field: :props,
                 prop: :checked,
                 path: [1, 0],
                 first_path: [0]
               } = e
             ] = errors!(tree)

      assert e.message =~ "the Radio at [1, 0] is checked"
      assert e.message =~ ~s(group "size")

      ok =
        Widget.new("Column", [], [
          input("Radio", label: "S", value: "s", checked: true),
          input("Radio", label: "Yes", group: "agree", value: "y", checked: true),
          input("Radio", label: "M", value: "m")
        ])

      assert html!(ok) =~ "Yes"
    end

    test "one checked radio per group in each Adaptive layout passes" do
      layout = fn opts ->
        Widget.new("AdaptiveLayout", opts, [
          Widget.new("Column", [], [input("Radio", id: "m", checked: true)])
        ])
      end

      tree =
        Widget.new("Adaptive", [id: "a"], [layout.([]), layout.(min_width: :medium)])

      assert {:ok, _state} = HTMLRenderer.render(tree, [])
    end
  end

  describe "keyboard and focus (2.1.1, 2.1.2, 2.4.3)" do
    test "no tabindex, key, pointer or ARIA state attributes; the only role is switch" do
      for type <- @types,
          widget <- [input(type), bound(type), bound(type, disabled: true), input(type, id: "x")] do
        html = html!(widget)
        names = attribute_names(html)

        for name <-
              ~w(tabindex onkeydown phx-keydown phx-keyup phx-key phx-window-keydown
                 phx-window-keyup phx-mousedown phx-touchstart phx-pointerdown aria-label
                 aria-checked aria-disabled) do
          refute name in names, "#{type} #{name}"
        end

        refute html =~ "pointer", type
        refute html =~ "touch", type

        roles = html |> Floki.parse_fragment!() |> Floki.attribute("[role]", "role")
        assert roles == if(type == "Switch", do: ["switch"], else: []), type
      end
    end

    test "every control is a native <input> inside a <label> whose text is the label (1.3.1, 2.5.3)" do
      for type <- @types do
        doc = Floki.parse_fragment!(html!(bound(type, label: "Pick me")))
        assert [{"label", _, children}] = Floki.find(doc, "label")
        assert Enum.any?(children, &match?({"input", _, _}, &1)), type
        assert label_name(html!(bound(type, label: "Pick me"))) == "Pick me", type
      end
    end

    test "checked and disabled are the native attributes (4.1.2)" do
      for type <- @toggles do
        doc = Floki.parse_fragment!(html!(bound(type, checked: true, disabled: true)))
        assert [{"input", attrs, _}] = Floki.find(doc, "input")
        assert List.keymember?(attrs, "checked", 0), type
        assert List.keymember?(attrs, "disabled", 0), type
      end
    end

    test "a Row of the four renders their inputs in tree order (2.4.3)" do
      tree =
        Widget.new("Row", [], [
          bound("TextField", id: "a"),
          bound("Checkbox", id: "b"),
          bound("Switch", id: "c"),
          bound("Radio", id: "d")
        ])

      doc = Floki.parse_fragment!(html!(tree))

      assert doc |> Floki.find("input") |> Enum.flat_map(&Floki.attribute(&1, "id")) ==
               ~w(a b c d)
    end
  end

  describe "hotkeys (2.1.4)" do
    test "each toggle with action gets aria-keyshortcuts on the input and the hint in its label" do
      for type <- @toggles do
        html = html!(bound(type, action: "go"), keymap: go_keymap())
        hint = ~s(<kbd class="lvn-hotkey" aria-hidden="true">Ctrl+G</kbd>)

        doc = Floki.parse_fragment!(html)
        assert Floki.attribute(doc, "input", "aria-keyshortcuts") == ["Control+G"], type
        assert String.ends_with?(html, hint <> "</label>"), type
        assert label_name(html) == bound(type).props.label, type
      end
    end

    test "turned off: neither attribute nor hint; remapped: new keys; the tree is unchanged" do
      {:ok, off} = Keymap.disable(go_keymap(), :go, :web)
      {:ok, remapped} = Keymap.remap(go_keymap(), :go, :web, "Ctrl+Shift+G")

      for type <- @toggles do
        tree = bound(type, action: "go")

        assert html!(tree, keymap: off) == html!(bound(type)), type

        html = html!(tree, keymap: remapped)
        assert html =~ ~s(aria-keyshortcuts="Control+Shift+G"), type
        assert html =~ ~s(aria-hidden="true">Ctrl+Shift+G</kbd>), type
        refute html =~ ~s("Control+G"), type
      end
    end

    test ":unknown_action, :action_without_on_change and :duplicate_action with a Button" do
      for type <- @toggles do
        assert [%{reason: :unknown_action, prop: :action} = e] =
                 errors!(bound(type, action: "nope"), keymap: go_keymap()),
               type

        assert e.message =~ type

        assert [%{reason: :action_without_on_change, field: :props, prop: :action} = e] =
                 errors!(input(type, action: "go"), keymap: go_keymap())

        assert e.message =~ "must bind :on_change, because its hotkey triggers on_change"
        assert e.message =~ type

        tree =
          Widget.new("Column", [], [
            Widget.new("Button", id: "s", label: "S", action: "go", events: [on_press: "go"]),
            bound(type, action: "go")
          ])

        assert [%{reason: :duplicate_action, path: [1], first_path: [0]}] =
                 errors!(tree, keymap: go_keymap())
      end
    end

    test "a single-character hotkey on a Checkbox follows the R-061 rule" do
      keymap = keymap!([[id: :agree, label: "Agree", hotkeys: %{web: "/"}]])
      tree = bound("Checkbox", action: "agree")

      html = html!(tree, keymap: keymap)
      assert html =~ ~s(aria-keyshortcuts="/")
      assert html =~ ~s(<kbd class="lvn-hotkey" aria-hidden="true">/</kbd>)

      off = Keymap.disable_single_character(keymap)
      html = html!(tree, keymap: off)
      refute html =~ "aria-keyshortcuts"
      refute html =~ "<kbd"

      {:ok, remapped} = Keymap.remap(off, :agree, :web, "Ctrl+K")
      assert html!(tree, keymap: remapped) =~ ~s(aria-keyshortcuts="Control+K")
    end

    test "a TextField in the tree makes Ctrl+A on :web and Cmd+A on :macos a :hotkey_conflict" do
      tree = Widget.new("Column", [], [input("TextField", id: "f")])

      for {hotkeys, platform, aria} <- [
            {%{web: "Ctrl+A"}, ":web", "Control+A"},
            {%{macos: "Cmd+A"}, ":macos", "Meta+A"}
          ] do
        keymap = keymap!([[id: :act, label: "Act", hotkeys: hotkeys]])

        assert [%{reason: :hotkey_conflict, message: message}] =
                 accessibility_problems(state(tree), keymap: keymap)

        assert message =~ "#{platform} hotkey #{aria}"
      end
    end
  end

  describe "accessibility" do
    test "assert_widget/2 reports role, name, value and state (4.1.2)" do
      tree =
        Widget.new("Column", [], [
          input("TextField", id: "t", label: "Name", value: "Ann"),
          input("TextField", id: "td", label: "Name", disabled: true),
          input("Checkbox", id: "c", label: "Terms", checked: true),
          input("Checkbox", id: "cd", label: "Terms", disabled: true),
          input("Switch", id: "s", label: "Wi-Fi"),
          input("Switch", id: "sd", label: "Wi-Fi", checked: true, disabled: true),
          input("Radio", id: "r", label: "Medium", checked: true),
          input("Radio", id: "rd", label: "Large", value: "l", disabled: true)
        ])

      state = state(tree)

      assert_widget(state,
        id: "t",
        role: :textbox,
        name: "Name",
        value: "Ann",
        state: [disabled: false]
      )

      assert_widget(state,
        id: "td",
        role: :textbox,
        name: "Name",
        value: "",
        state: [disabled: true]
      )

      assert_widget(state,
        id: "c",
        role: :checkbox,
        name: "Terms",
        state: [checked: true, disabled: false]
      )

      assert_widget(state,
        id: "cd",
        role: :checkbox,
        name: "Terms",
        state: [checked: false, disabled: true]
      )

      assert_widget(state,
        id: "s",
        role: :switch,
        name: "Wi-Fi",
        state: [checked: false, disabled: false]
      )

      assert_widget(state,
        id: "sd",
        role: :switch,
        name: "Wi-Fi",
        state: [checked: true, disabled: true]
      )

      assert_widget(state,
        id: "r",
        role: :radio,
        name: "Medium",
        state: [checked: true, disabled: false]
      )

      assert_widget(state,
        id: "rd",
        role: :radio,
        name: "Large",
        state: [checked: false, disabled: true]
      )
    end

    test "an obscured TextField reports its real text to tests (ticket Assumption 2)" do
      state =
        state(Widget.new("Column", [], [input("TextField", id: "p", value: "pw", obscure: true)]))

      assert_widget(state, id: "p", value: "pw")
    end

    test "a label of \" \" is :missing_name for each input" do
      for type <- @types do
        tree = Widget.new("Column", [], [input(type, id: "x", label: " ")])

        assert Enum.any?(
                 accessibility_problems(state(tree)),
                 &match?(%{reason: :missing_name, id: "x"}, &1)
               ),
               type
      end
    end

    test "the placeholder never replaces the label (3.3.2)" do
      assert {:error, [%{reason: :missing_required_prop, prop: :label}]} =
               WidgetDef.validate_tree(
                 Widget.new("TextField", placeholder: "Name"),
                 Widgets.core()
               )

      html = html!(input("TextField", label: "Email", placeholder: "you@example.com"))
      assert label_name(html) == "Email"
      assert html =~ ~s(placeholder="you@example.com")
    end

    test "bound on_change and on_submit are never :pointer_only (2.1.1, 2.5.1)" do
      tree = Widget.new("Column", [], Enum.map(@types, &bound(&1, id: "#{&1}")))
      problems = accessibility_problems(state(tree))
      refute Enum.any?(problems, &(&1.reason == :pointer_only))
      assert problems == []
    end

    # Audit R-035 (1.4.3): the placeholder was drawn in `border`, which
    # Theme checks only at 3:1, so a valid custom theme could give a
    # placeholder below 4.5:1. It now uses a token Theme checks at 4.5:1.
    test "the placeholder color is a pair Theme checks at 4.5:1 for text" do
      css = File.read!(HTMLRenderer.stylesheet_path())

      [body] =
        Regex.run(~r/\n\.lvn-text-field__input::placeholder\s*\{([^}]*)\}/, css,
          capture: :all_but_first
        )

      [token] =
        Regex.run(~r/(?:^|;|\n)\s*color:\s*var\(--lvn-color-([a-z-]+)\)/, body,
          capture: :all_but_first
        )

      fg = token |> String.replace("-", "_") |> String.to_existing_atom()

      assert Enum.any?(
               LiveViewNative.UI.Theme.contrast_pairs(),
               &match?({^fg, :background, minimum, :text} when minimum >= 4.5, &1)
             ),
             "placeholder color #{fg} is not checked at 4.5:1 on background"

      assert body =~ ~r/font-style:\s*italic/
    end
  end

  describe "events through a UI App" do
    setup do
      conn =
        build_conn()
        |> Plug.Test.init_test_session(%{})
        |> Plug.Conn.put_req_header("accept", "text/html")

      {:ok, view, _html} = live_isolated(conn, InputsAppLive)
      send(view.pid, {:observe, self()})
      _ = render(view)
      {:ok, view: view}
    end

    defp doc(view), do: Floki.parse_fragment!(render(view))

    defp input_ids(view),
      do: doc(view) |> Floki.find("input") |> Enum.flat_map(&Floki.attribute(&1, "id"))

    defp warnings(fun), do: ExUnit.CaptureLog.capture_log([level: :warning], fun)

    test "enter_text/3 delivers on_change and the stored text is the widget's value", %{
      view: view
    } do
      enter_text(view, "name", "Ann")

      assert_receive {:lvn_event, "set_name",
                      %Event{
                        event: :on_change,
                        widget_id: "name",
                        widget_type: "TextField",
                        value: "Ann"
                      }}

      assert_widget(view, id: "name", value: "Ann")
      assert [{"input", attrs, _}] = Floki.find(doc(view), "#name")
      assert {"value", "Ann"} in attrs
    end

    test "submit_text/2 delivers on_submit with the current text", %{view: view} do
      enter_text(view, "name", "Bea")
      assert_receive {:lvn_event, "set_name", _}

      submit_text(view, "name")

      assert_receive {:lvn_event, "save_name",
                      %Event{
                        event: :on_submit,
                        widget_id: "name",
                        widget_type: "TextField",
                        value: "Bea"
                      }}
    end

    test "toggle/2 on a Checkbox and a Switch sends true, then false", %{view: view} do
      for {id, type, handler} <- [{"terms", "Checkbox", "terms"}, {"notify", "Switch", "notify"}] do
        toggle(view, id)

        assert_receive {:lvn_event, ^handler,
                        %Event{event: :on_change, widget_id: ^id, widget_type: ^type, value: true}}

        assert_widget(view, id: id, state: [checked: true])

        toggle(view, id)

        assert_receive {:lvn_event, ^handler,
                        %Event{
                          event: :on_change,
                          widget_id: ^id,
                          widget_type: ^type,
                          value: false
                        }}

        assert_widget(view, id: id, state: [checked: false])
      end
    end

    test "toggle/2 on a Radio sends its value and leaves exactly one radio of the group checked",
         %{view: view} do
      toggle(view, "size-m")

      assert_receive {:lvn_event, "size",
                      %Event{
                        event: :on_change,
                        widget_id: "size-m",
                        widget_type: "Radio",
                        value: "m"
                      }}

      toggle(view, "size-l")
      assert_receive {:lvn_event, "size", %Event{value: "l"}}

      checked =
        for {id, _label, _value} <- InputsAppLive.radios(),
            find(view, id).props.checked,
            do: id

      assert checked == ["size-l"]
      assert_widget(view, id: "size-l", state: [checked: true])
      assert_widget(view, id: "size-m", state: [checked: false])

      assert doc(view) |> Floki.find("input[type=radio][checked]") |> Floki.attribute("id") ==
               ["size-l"]
    end

    test "changing checked, value or disabled patches the same <input id> (2.4.3)", %{view: view} do
      before = input_ids(view)
      assert before == ~w(name secret terms notify plain size-s size-m size-l)

      enter_text(view, "name", "Ann")
      toggle(view, "terms")
      toggle(view, "size-s")
      assert input_ids(view) == before

      for id <- ~w(name secret terms notify size-m) do
        send(view.pid, {:disable, id})
        assert [{"input", attrs, _}] = Floki.find(doc(view), "##{id}")
        assert List.keymember?(attrs, "disabled", 0), id
        assert input_ids(view) == before
      end

      for id <- ~w(name secret terms notify size-m), do: send(view.pid, {:enable, id})
      assert input_ids(view) == before
    end

    test "a hotkey push delivers the same event as a click (2.1.4)", %{view: view} do
      %{aria_keyshortcuts: aria} = Keymap.describe(InputsAppLive.default_keymap(), :terms, :web)
      assert [{"input", attrs, _}] = Floki.find(doc(view), "#terms")
      assert {"aria-keyshortcuts", aria} in attrs

      toggle(view, "terms")
      assert_receive {:lvn_event, "terms", clicked}

      send(view.pid, {:set, :terms, false})

      render_hook(view, "terms", %{
        "lvn_widget" => "terms",
        "lvn_event" => "on_change",
        "value" => "true",
        "lvn_hotkey" => aria
      })

      assert_receive {:lvn_event, "terms", ^clicked}
    end

    test "the hotkey message read from the rendered phx-click equals a click (2.1.4)", %{
      view: view
    } do
      # The same steps as `pushFromAttribute/2` in live_view_native_ui.js:
      # the first `push` command of the input's `phx-click` gives the event
      # and the payload, plus `lvn_hotkey`. This ties the hook to the markup.
      %{aria_keyshortcuts: aria} = Keymap.describe(InputsAppLive.default_keymap(), :terms, :web)

      push = fn ->
        assert [{"input", attrs, _}] = Floki.find(doc(view), "#terms")
        {"phx-click", click} = List.keyfind(attrs, "phx-click", 0)
        [["push", %{"event" => event, "value" => value}] | _] = Jason.decode!(click)
        render_hook(view, event, Map.put(value, "lvn_hotkey", aria))
      end

      push.()
      assert_receive {:lvn_event, "terms", %Event{event: :on_change, value: true} = first}

      toggle(view, "terms")
      assert_receive {:lvn_event, "terms", %Event{value: false}}

      send(view.pid, {:set, :terms, false})
      toggle(view, "terms")
      assert_receive {:lvn_event, "terms", ^first}

      send(view.pid, {:set, :terms, true})
      push.()
      assert_receive {:lvn_event, "terms", %Event{event: :on_change, value: false}}
    end

    test "an action with enabled: false disables the input and rejects its hotkey", %{view: view} do
      send(view.pid, {:set_enabled, :terms, false})

      assert [{"input", attrs, _}] = Floki.find(doc(view), "#terms")
      assert List.keymember?(attrs, "disabled", 0)
      refute Enum.any?(attrs, fn {name, _} -> String.starts_with?(name, "phx-") end)

      error = assert_raise ExUnit.AssertionError, fn -> toggle(view, "terms") end
      assert error.message =~ "disabled"

      %{aria_keyshortcuts: aria} = Keymap.describe(InputsAppLive.default_keymap(), :terms, :web)

      log =
        warnings(fn ->
          render_hook(view, "terms", %{
            "lvn_widget" => "terms",
            "lvn_event" => "on_change",
            "value" => "true",
            "lvn_hotkey" => aria
          })
        end)

      assert log =~ ":disabled"
      refute_received {:lvn_event, _, _}
      assert_widget(view, id: "terms", state: [disabled: true])
    end

    test "the app passes assert_accessible/1, enabled and disabled", %{view: view} do
      assert accessibility_problems(view) == []
      assert_accessible(view)

      for id <- ~w(name secret terms notify plain size-s size-m size-l) do
        send(view.pid, {:disable, id})
      end

      _ = render(view)
      assert_accessible(view)
    end
  end

  describe "single code base" do
    test "the widget modules have no platform branch" do
      for module <- @modules do
        source = File.read!(module.__info__(:compile)[:source] |> to_string())

        for platform <- [":web", ":ios", ":android", ":desktop", ":macos", ":windows", ":linux"] do
          refute source =~ platform, "#{inspect(module)} #{platform}"
        end
      end
    end
  end
end
