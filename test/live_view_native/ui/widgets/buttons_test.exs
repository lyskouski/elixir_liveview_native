defmodule LiveViewNative.UI.Widgets.ButtonsTest do
  # ElevatedButton, TextButton, OutlinedButton, IconButton and
  # FloatingActionButton (docs/adr/R-025.md): definitions, templates, exact
  # HTML, render errors, events, accessibility, keyboard and hotkeys. Not
  # async: the event tests run a LiveView under the shared test endpoint.
  use ExUnit.Case, async: false
  use LiveViewNative.UI.Test

  import LiveViewNative.Component, only: [sigil_LVN: 2]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias LiveViewNative.UI.{
    Action,
    Event,
    HTMLRenderer,
    Icons,
    Template,
    TestRenderer,
    Widget,
    WidgetDef,
    Widgets
  }

  alias LiveViewNative.UI.Action.Keymap
  alias LiveViewNativeTest.UI.ButtonsAppLive

  alias LiveViewNative.UI.Widgets.{
    Button,
    ElevatedButton,
    FloatingActionButton,
    IconButton,
    OutlinedButton,
    TextButton
  }

  @endpoint LiveViewNativeTest.Endpoint

  @modules [ElevatedButton, TextButton, OutlinedButton, IconButton, FloatingActionButton]
  @types ~w(ElevatedButton TextButton OutlinedButton IconButton FloatingActionButton)
  @label_types ~w(ElevatedButton TextButton OutlinedButton)
  @kind %{
    "ElevatedButton" => "elevated",
    "TextButton" => "text",
    "OutlinedButton" => "outlined"
  }
  @evil "<b>&\""
  @evil_escaped "&lt;b&gt;&amp;&quot;"

  defp glyph(name) do
    ~s(<svg class="lvn-icon" viewBox="0 0 24 24" focusable="false" aria-hidden="true">) <>
      Icons.svg(name) <> "</svg>"
  end

  # Required props of each type, plus `extra`.
  defp button(type, extra \\ [])

  defp button(type, extra) when type in ["IconButton", "FloatingActionButton"],
    do: Widget.new(type, Keyword.merge([icon: "add", label: "Add"], extra))

  defp button(type, extra), do: Widget.new(type, Keyword.merge([label: "Save"], extra))

  defp bound(type, extra \\ []),
    do: button(type, Keyword.merge([id: "b", events: [on_press: "go"]], extra))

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

  defp attribute_names(html) do
    html
    |> Floki.parse_fragment!()
    |> Floki.find("*")
    |> Enum.flat_map(fn {_tag, attrs, _} -> Enum.map(attrs, &elem(&1, 0)) end)
  end

  # Text a screen reader uses as the name: text outside aria-hidden nodes,
  # or the aria-label when there is one.
  defp accessible_name(html) do
    [button] = html |> Floki.parse_fragment!() |> Floki.find("button")

    case Floki.attribute(button, "aria-label") do
      [label] -> label
      [] -> button |> Floki.filter_out("[aria-hidden=true]") |> Floki.text()
    end
  end

  describe "definitions" do
    test "the three text-label buttons declare label, disabled, width and action" do
      for module <- [ElevatedButton, TextButton, OutlinedButton] do
        props = module.__widget_def__().props

        assert Enum.map(props, &{&1.name, &1.type, &1.required, &1.default}) == [
                 {:label, :string, true, nil},
                 {:disabled, :boolean, false, false},
                 {:width, :number, false, nil},
                 {:action, :string, false, nil}
               ],
               inspect(module)
      end
    end

    test "IconButton and FloatingActionButton declare icon, label and their flags" do
      names = fn module -> Enum.map(module.__widget_def__().props, & &1.name) end
      assert names.(IconButton) == [:icon, :label, :disabled, :action]
      assert names.(FloatingActionButton) == [:icon, :label, :extended, :disabled, :action]

      for module <- [IconButton, FloatingActionButton] do
        [icon | _] = module.__widget_def__().props
        assert icon.type == {:one_of, Icons.names()}
        assert icon.required
      end
    end

    test "validate_props/1 fills the defaults" do
      assert IconButton.validate_props(%{icon: "delete", label: "Delete"}) ==
               {:ok, %{icon: "delete", label: "Delete", disabled: false}}

      assert FloatingActionButton.validate_props(%{icon: "add", label: "New"}) ==
               {:ok, %{icon: "add", label: "New", extended: false, disabled: false}}

      assert ElevatedButton.validate_props(%{label: "Go"}) ==
               {:ok, %{label: "Go", disabled: false}}
    end

    test "each type has only :on_press and the same accessibility as Button" do
      for module <- @modules do
        definition = module.__widget_def__()
        assert definition.events == Button.__widget_def__().events, inspect(module)
        assert definition.accessibility == Button.__widget_def__().accessibility

        assert definition.accessibility.role == :button
        assert definition.accessibility.name == {:prop, :label}
        assert definition.accessibility.state == %{disabled: {:prop, :disabled}}
      end

      assert Enum.map(@modules, & &1.__widget_def__().type) == @types
    end

    test "core/0 has the five buttons in order after Icon (R-026 adds four inputs after them)" do
      core = Widgets.core()
      assert length(core) == 38
      assert Enum.slice(core, 24, 6) == [Widgets.Icon | @modules]
    end

    test "Widgets moduledoc lists each and points at the ADR" do
      {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(Widgets)

      for module <- @modules do
        assert doc =~ inspect(module)
      end

      assert doc =~ "docs/adr/R-025.md"
      assert doc =~ "R-028 to R-034"
    end

    test "each moduledoc has an Accessibility section" do
      for module <- @modules do
        {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(module)
        assert doc =~ "## Accessibility", inspect(module)
        assert doc =~ "docs/adr/R-025.md", inspect(module)
        assert doc =~ "4.1.2", inspect(module)
        assert doc =~ "2.1.4", inspect(module)
      end
    end
  end

  describe "validate_tree/2" do
    test "accepts each with its required props" do
      for type <- @types do
        assert {:ok, %Widget{type: ^type}} =
                 WidgetDef.validate_tree(button(type), Widgets.core())
      end
    end

    test "rejects a missing label" do
      for type <- @types do
        props = if type in @label_types, do: [], else: [icon: "add"]

        assert {:error, [%{reason: :missing_required_prop, prop: :label}]} =
                 WidgetDef.validate_tree(Widget.new(type, props), Widgets.core()),
               type
      end
    end

    test "rejects a missing or unknown icon on IconButton and FloatingActionButton" do
      for type <- ["IconButton", "FloatingActionButton"] do
        assert {:error, [%{reason: :missing_required_prop, prop: :icon}]} =
                 WidgetDef.validate_tree(Widget.new(type, label: "A"), Widgets.core())

        assert {:error, [%{reason: :invalid_prop_value, prop: :icon}]} =
                 WidgetDef.validate_tree(
                   Widget.new(type, icon: "no_such_icon", label: "A"),
                   Widgets.core()
                 )
      end
    end
  end

  describe "~LVN templates" do
    test "an IconButton with a bare disabled and a bound on_press" do
      assigns = %{}

      rendered = ~LVN"""
      <IconButton id="del" icon="delete" label="Delete" on_press="delete" disabled />
      """

      assert {:ok, %Widget{} = widget} = Template.to_widget(rendered, widgets: Widgets.core())
      assert widget.type == "IconButton"
      assert widget.id == "del"
      assert widget.events == %{on_press: "delete"}
      assert widget.children == []
      assert widget.props.icon == "delete"
      assert widget.props.label == "Delete"
      assert widget.props.disabled == true
    end

    test "every kind, with defaults and an extended FloatingActionButton" do
      assigns = %{}

      rendered = ~LVN"""
      <Row><ElevatedButton label="E" width="120" /><TextButton label="T" /><OutlinedButton label="O" action="save" /><FloatingActionButton icon="add" label="New" extended /><FloatingActionButton icon="add" label="Add" /></Row>
      """

      assert {:ok, %Widget{children: [e, t, o, fab_x, fab]}} =
               Template.to_widget(rendered, widgets: Widgets.core())

      assert {e.type, e.props.width} == {"ElevatedButton", 120}
      assert t.type == "TextButton"
      assert {o.type, o.props.action} == {"OutlinedButton", "save"}
      assert fab_x.props.extended == true

      {:ok, filled} = FloatingActionButton.validate_props(fab.props)
      assert filled.extended == false
      assert filled.disabled == false
      {:ok, filled} = TextButton.validate_props(t.props)
      assert filled.disabled == false
    end
  end

  describe "rendering" do
    test "the three text-label buttons" do
      for type <- @label_types do
        kind = @kind[type]

        assert html!(button(type)) ==
                 ~s(<button class="lvn-button lvn-button--#{kind}" type="button">Save</button>)

        assert html!(button(type, width: 120)) ==
                 ~s(<button class="lvn-button lvn-button--#{kind}" type="button" ) <>
                   ~s(style="width:7.5rem">Save</button>)
      end
    end

    test "IconButton is named by aria-label and its glyph is aria-hidden" do
      html = html!(Widget.new("IconButton", icon: "delete", label: "Delete"))

      assert html ==
               ~s(<button class="lvn-button lvn-button--icon" type="button" aria-label="Delete">) <>
                 glyph("delete") <> "</button>"

      # The label is not text content.
      assert html |> Floki.parse_fragment!() |> Floki.text() |> String.trim() == ""
    end

    test "FloatingActionButton, not extended and extended" do
      assert html!(Widget.new("FloatingActionButton", icon: "add", label: "New")) ==
               ~s(<button class="lvn-button lvn-button--fab" type="button" aria-label="New">) <>
                 glyph("add") <> "</button>"

      assert html!(Widget.new("FloatingActionButton", icon: "add", label: "New", extended: true)) ==
               ~s(<button class="lvn-button lvn-button--fab lvn-button--fab-extended" ) <>
                 ~s(type="button">) <> glyph("add") <> "New</button>"
    end

    test "the label is escaped as text and as aria-label" do
      assert html!(button("TextButton", label: @evil)) =~ ">#{@evil_escaped}</button>"

      assert html!(button("IconButton", label: @evil)) =~ ~s(aria-label="#{@evil_escaped}")

      assert html!(button("FloatingActionButton", label: @evil, extended: true)) =~
               "</svg>#{@evil_escaped}</button>"
    end

    test "disabled adds the bare attribute and no phx-* attribute" do
      for type <- @types do
        html = html!(bound(type, disabled: true))
        assert [{"button", attrs, _}] = Floki.parse_fragment!(html)
        assert List.keymember?(attrs, "disabled", 0), type
        assert html =~ ~r/ disabled[ >]/, type
        refute html =~ "phx-", type
      end

      assert html!(button("ElevatedButton", disabled: true)) ==
               ~s(<button class="lvn-button lvn-button--elevated" type="button" disabled>Save</button>)

      assert html!(button("IconButton", icon: "delete", label: "Delete", disabled: true)) ==
               ~s(<button class="lvn-button lvn-button--icon" type="button" aria-label="Delete" ) <>
                 ~s(disabled>) <> glyph("delete") <> "</button>"
    end

    test "a bound on_press is phx-click with the two phx-value attributes, and nothing else" do
      for type <- @types do
        html = html!(bound(type))

        assert html =~
                 ~s( phx-click="go" phx-value-lvn_widget="b" phx-value-lvn_event="on_press">),
               type

        assert html =~ ~r/^<button id="b" class="lvn-button /, type

        names = attribute_names(html)

        for name <-
              ~w(tabindex role onkeydown phx-keydown phx-keyup phx-window-keydown phx-window-keyup
                 phx-mousedown phx-touchstart phx-pointerdown phx-blur phx-focus) do
          refute name in names, "#{type} #{name}"
        end
      end

      assert html!(bound("TextButton")) ==
               ~s(<button id="b" class="lvn-button lvn-button--text" type="button" ) <>
                 ~s(phx-click="go" phx-value-lvn_widget="b" phx-value-lvn_event="on_press">) <>
                 "Save</button>"
    end

    test "Button output is unchanged" do
      assert html!(Widget.new("Button", label: "Save")) ==
               ~s(<button class="lvn-button lvn-button--filled" type="button">Save</button>)

      assert html!(
               Widget.new("Button",
                 id: "s",
                 label: "Save",
                 variant: :outlined,
                 width: 120,
                 events: [on_press: "go"]
               )
             ) ==
               ~s(<button id="s" class="lvn-button lvn-button--outlined" type="button" ) <>
                 ~s(style="width:7.5rem" phx-click="go" phx-value-lvn_widget="s" ) <>
                 ~s(phx-value-lvn_event="on_press">Save</button>)
    end

    test "OutlinedButton has the same classes as Button variant: :outlined" do
      outlined = html!(button("OutlinedButton"))
      button = html!(Widget.new("Button", label: "Save", variant: :outlined))
      assert outlined == button
    end

    test "focus order is tree order, with no tabindex (2.4.3)" do
      tree =
        Widget.new(
          "Row",
          [],
          Enum.map(@types, fn type -> bound(type, id: String.downcase(type)) end)
        )

      html = html!(tree)
      doc = Floki.parse_fragment!(html)

      assert doc |> Floki.find("button") |> Enum.flat_map(&Floki.attribute(&1, "id")) ==
               Enum.map(@types, &String.downcase/1)

      assert doc |> Floki.find("button") |> Enum.flat_map(&Floki.attribute(&1, "type")) ==
               List.duplicate("button", 5)

      refute html =~ "tabindex"
    end
  end

  describe "render errors" do
    test "a child is :children_not_allowed" do
      for type <- @types, child <- ["x", Widget.new("Text", [], ["x"])] do
        tree = Widget.new(type, button(type).props |> Map.to_list(), [child])

        assert [%{reason: :children_not_allowed, field: :children, path: []} = e] = errors!(tree),
               type

        assert e.message =~ "must have no children"
        assert e.message =~ type
      end

      assert [%{message: message}] =
               errors!(Widget.new("IconButton", [icon: "add", label: "A"], ["x"]))

      assert message ==
               "an IconButton must have no children, its content comes from its :icon and " <>
                 ":label props; remove the children"

      assert [%{message: message}] = errors!(Widget.new("TextButton", [label: "A"], ["x"]))

      assert message ==
               "a TextButton must have no children, its visible text comes from its :label " <>
                 "prop; remove the children and set :label instead"
    end

    test "a blank or whitespace-only label is :blank_label" do
      for type <- @types, label <- ["", "  ", "\n\t"] do
        assert [%{reason: :blank_label, field: :props, prop: :label} = e] =
                 errors!(button(type, label: label)),
               type

        assert e.message =~ type
      end

      assert [%{message: message}] = errors!(button("FloatingActionButton", label: " "))
      assert message =~ "a FloatingActionButton's :label is its accessible name"
      assert message =~ "shows only an icon"

      assert [%{message: message}] = errors!(button("ElevatedButton", label: " "))

      assert message ==
               "an ElevatedButton's :label is its visible text and its accessible name, so it " <>
                 "cannot be empty or only whitespace; set :label to text that says what the " <>
                 "button does"
    end

    test "Button messages are unchanged" do
      assert [%{message: blank}] = errors!(Widget.new("Button", label: " "))

      assert blank ==
               "a Button's :label is its visible text and its accessible name, so it cannot be " <>
                 "empty or only whitespace; set :label to text that says what the button does"

      assert [%{message: children}] = errors!(Widget.new("Button", [label: "A"], ["x"]))

      assert children ==
               "a Button must have no children, its visible text comes from its :label prop; " <>
                 "remove the children and set :label instead"
    end

    test "a bound event without an id is :missing_id" do
      for type <- @types do
        assert [%{reason: :missing_id, field: :events}] =
                 errors!(button(type, events: [on_press: "go"])),
               type
      end
    end

    test "inside a ListView item that binds on_select it is :nested_interactive" do
      for type <- @types do
        tree =
          Widget.new("ListView", [id: "l", label: "Items", events: [on_select: "pick"]], [
            Widget.new("Row", [id: "i"], [button(type)])
          ])

        assert [%{reason: :nested_interactive, path: [0, 0], field: :type} = e] = errors!(tree),
               type

        assert e.message =~ type
      end
    end

    test "inside a ListView without on_select it renders" do
      for type <- @types do
        tree =
          Widget.new("ListView", [id: "l", label: "Items"], [
            Widget.new("Row", [id: "i"], [bound(type)])
          ])

        assert html!(tree) =~ ~s(phx-value-lvn_widget="b"), type
      end
    end
  end

  describe "hotkeys" do
    test "each kind with action renders aria-keyshortcuts and the hint last" do
      for type <- @types do
        html = html!(bound(type, action: "go"), keymap: go_keymap())
        hint = ~s(<kbd class="lvn-hotkey" aria-hidden="true">Ctrl+G</kbd>)

        assert html =~ ~s( aria-keyshortcuts="Control+G" phx-click="go"), type
        assert String.ends_with?(html, hint <> "</button>"), type
        assert accessible_name(html) == button(type).props.label, type
      end

      assert html!(bound("IconButton", action: "go"), keymap: go_keymap()) ==
               ~s(<button id="b" class="lvn-button lvn-button--icon" type="button" ) <>
                 ~s(aria-label="Add" aria-keyshortcuts="Control+G" phx-click="go" ) <>
                 ~s(phx-value-lvn_widget="b" phx-value-lvn_event="on_press">) <>
                 glyph("add") <>
                 ~s(<kbd class="lvn-hotkey" aria-hidden="true">Ctrl+G</kbd></button>)

      assert html!(bound("FloatingActionButton", action: "go", extended: true),
               keymap: go_keymap()
             ) =~
               "</svg>Add<kbd"
    end

    test "both values come from Keymap.describe/3" do
      %{aria_keyshortcuts: aria, hotkey_text: text} = Keymap.describe(go_keymap(), :go, :web)

      for type <- @types do
        doc = Floki.parse_fragment!(html!(bound(type, action: "go"), keymap: go_keymap()))
        assert Floki.attribute(doc, "button", "aria-keyshortcuts") == [aria]
        assert doc |> Floki.find("kbd") |> Floki.text() == text
      end
    end

    test "turned off: no attribute and no hint, the same as without action; remapped: new keys" do
      {:ok, off} = Keymap.disable(go_keymap(), :go, :web)
      {:ok, remapped} = Keymap.remap(go_keymap(), :go, :web, "Ctrl+Shift+G")

      for type <- @types do
        tree = bound(type, action: "go")

        assert html!(tree, keymap: off) == html!(bound(type)), type

        html = html!(tree, keymap: remapped)
        assert html =~ ~s(aria-keyshortcuts="Control+Shift+G"), type
        assert html =~ ~s(aria-hidden="true">Ctrl+Shift+G</kbd>), type
        refute html =~ ~s("Control+G"), type
      end
    end

    test ":unknown_action and :action_without_on_press for each kind" do
      for type <- @types do
        assert [%{reason: :unknown_action, prop: :action} = e] =
                 errors!(bound(type, action: "nope"), keymap: go_keymap()),
               type

        assert e.message =~ type
        assert e.message =~ ~s("nope")

        assert [%{reason: :unknown_action} = e] = errors!(bound(type, action: "go"))
        assert e.message =~ "no keymap"

        assert [%{reason: :action_without_on_press} = e] =
                 errors!(button(type, action: "go"), keymap: go_keymap())

        assert e.message =~ type
      end
    end

    test ":duplicate_action across two different button types" do
      tree =
        Widget.new("Column", [], [
          bound("TextButton", id: "t", action: "go"),
          Widget.new("Row", [], [bound("IconButton", id: "i", action: "go")])
        ])

      assert [%{reason: :duplicate_action, path: [1, 0], first_path: [0]} = e] =
               errors!(tree, keymap: go_keymap())

      assert e.message =~ "the IconButton at [1, 0]"

      tree =
        Widget.new("Column", [], [
          Widget.new("Button", id: "s", label: "S", action: "go", events: [on_press: "go"]),
          bound("FloatingActionButton", action: "go")
        ])

      assert [%{reason: :duplicate_action, path: [1], first_path: [0]}] =
               errors!(tree, keymap: go_keymap())
    end

    test "a single-character hotkey on an IconButton follows the keymap rules (2.1.4)" do
      # R-061: a single-character hotkey is active only while it can be
      # turned off or remapped. The keymap does both, and the output follows.
      keymap = keymap!([[id: :search, label: "Search", hotkeys: %{web: "/"}]])

      tree =
        Widget.new("IconButton",
          id: "s",
          icon: "search",
          label: "Search",
          action: "search",
          events: [on_press: "s"]
        )

      html = html!(tree, keymap: keymap)
      assert html =~ ~s(aria-keyshortcuts="/")
      assert html =~ ~s(<kbd class="lvn-hotkey" aria-hidden="true">/</kbd>)

      off = Keymap.disable_single_character(keymap)
      html = html!(tree, keymap: off)
      refute html =~ "aria-keyshortcuts"
      refute html =~ "<kbd"

      {:ok, remapped} = Keymap.remap(off, :search, :web, "Ctrl+K")
      assert html!(tree, keymap: remapped) =~ ~s(aria-keyshortcuts="Control+K")
    end

    test "HTMLRenderer.__button_types__/0 lists all six" do
      assert HTMLRenderer.__button_types__() == ["Button" | @types]
    end
  end

  describe "events through a UI App" do
    setup do
      conn =
        build_conn()
        |> Plug.Test.init_test_session(%{})
        |> Plug.Conn.put_req_header("accept", "text/html")

      {:ok, view, _html} = live_isolated(conn, ButtonsAppLive)
      send(view.pid, {:observe, self()})
      _ = render(view)
      {:ok, view: view}
    end

    defp tree(view), do: ButtonsAppLive.widget_tree(:sys.get_state(view.pid).socket.assigns)

    defp doc(view), do: Floki.parse_fragment!(render(view))

    defp warnings(fun), do: ExUnit.CaptureLog.capture_log([level: :warning], fun)

    test "tap/2 on each enabled kind calls handle_event/3 with the %Event{} (2.1.1)", %{
      view: view
    } do
      for {id, type, _props, _action, _hotkey} <- ButtonsAppLive.buttons() do
        tap(view, id)

        assert_receive {:lvn_event, "press",
                        %Event{event: :on_press, widget_id: ^id, widget_type: ^type, value: nil}}
      end
    end

    test "tap/2 on a disabled kind fails, and forged params are {:error, :disabled} (4.1.2)",
         %{view: view} do
      for {id, _type, _props, _action, _hotkey} <- ButtonsAppLive.buttons() do
        send(view.pid, {:disable, id})
        _ = render(view)

        error = assert_raise ExUnit.AssertionError, fn -> tap(view, id) end
        assert error.message =~ "disabled", id

        assert Event.decode(tree(view), Widgets.core(), %{
                 "lvn_widget" => id,
                 "lvn_event" => "on_press"
               }) == {:error, :disabled}

        log =
          warnings(fn ->
            render_hook(view, "press", %{"lvn_widget" => id, "lvn_event" => "on_press"})
          end)

        assert log =~ ":disabled", id
        refute_received {:lvn_event, _, _}
      end
    end

    test "changing disabled or extended patches the same <button id> (2.4.3)", %{view: view} do
      for {id, _type, _props, _action, _hotkey} <- ButtonsAppLive.buttons() do
        assert [{"button", attrs, _}] = Floki.find(doc(view), "##{id}")
        refute List.keymember?(attrs, "disabled", 0)

        send(view.pid, {:disable, id})
        assert [{"button", attrs, _}] = Floki.find(doc(view), "##{id}")
        assert List.keymember?(attrs, "disabled", 0)

        send(view.pid, {:enable, id})
        assert [{"button", attrs, _}] = Floki.find(doc(view), "##{id}")
        refute List.keymember?(attrs, "disabled", 0)
      end

      send(view.pid, {:extended, true})
      assert [{"button", attrs, _}] = Floki.find(doc(view), "#fab")
      assert {"class", "lvn-button lvn-button--fab lvn-button--fab-extended"} in attrs

      # The element id is the widget id, so LiveView's DOM patching keeps
      # the same element, and focus, across the update.
      assert doc(view) |> Floki.find("button") |> Enum.flat_map(&Floki.attribute(&1, "id")) ==
               ~w(elevated text outlined icon fab)
    end

    test "a hotkey push for each kind calls handle_event/3 like a click (2.1.4)", %{view: view} do
      for {id, type, _props, action, _hotkey} <- ButtonsAppLive.buttons() do
        %{aria_keyshortcuts: aria} =
          Keymap.describe(ButtonsAppLive.default_keymap(), String.to_existing_atom(action), :web)

        assert [{"button", attrs, _}] = Floki.find(doc(view), "##{id}")
        assert {"aria-keyshortcuts", aria} in attrs

        render_hook(view, "press", %{
          "lvn_widget" => id,
          "lvn_event" => "on_press",
          "lvn_hotkey" => aria
        })

        assert_receive {:lvn_event, "press", %Event{widget_id: ^id, widget_type: ^type}}
      end
    end

    test "an action with enabled: false disables its button and rejects its hotkey", %{
      view: view
    } do
      for {id, _type, _props, action, _hotkey} <- ButtonsAppLive.buttons() do
        action_id = String.to_existing_atom(action)
        send(view.pid, {:set_enabled, action_id, false})

        assert [{"button", attrs, _}] = Floki.find(doc(view), "##{id}")
        assert List.keymember?(attrs, "disabled", 0), id
        refute Enum.any?(attrs, fn {name, _} -> String.starts_with?(name, "phx-") end)

        %{aria_keyshortcuts: aria} =
          Keymap.describe(ButtonsAppLive.default_keymap(), action_id, :web)

        log =
          warnings(fn ->
            render_hook(view, "press", %{
              "lvn_widget" => id,
              "lvn_event" => "on_press",
              "lvn_hotkey" => aria
            })
          end)

        assert log =~ ":disabled", id
        refute_received {:lvn_event, _, _}
        assert_widget(view, id: id, state: [disabled: true])
      end
    end

    test "the app passes assert_accessible/1, enabled and disabled", %{view: view} do
      assert accessibility_problems(view) == []
      assert_accessible(view)

      for {id, _type, _props, _action, _hotkey} <- ButtonsAppLive.buttons() do
        send(view.pid, {:disable, id})
      end

      _ = render(view)
      assert_accessible(view)
    end
  end

  describe "accessibility" do
    test "assert_widget/2 reports role, name and disabled state for each kind (4.1.2)" do
      tree =
        Widget.new("Row", [], [
          Widget.new("ElevatedButton", id: "e", label: "Elevated"),
          Widget.new("TextButton", id: "t", label: "Text"),
          Widget.new("OutlinedButton", id: "o", label: "Outlined"),
          Widget.new("IconButton", id: "i", icon: "delete", label: "Delete"),
          Widget.new("FloatingActionButton", id: "f", icon: "add", label: "New"),
          Widget.new("FloatingActionButton", id: "fx", icon: "add", label: "New", extended: true),
          Widget.new("ElevatedButton", id: "de", label: "Elevated", disabled: true),
          Widget.new("TextButton", id: "dt", label: "Text", disabled: true),
          Widget.new("OutlinedButton", id: "do", label: "Outlined", disabled: true),
          Widget.new("IconButton", id: "di", icon: "delete", label: "Delete", disabled: true),
          Widget.new("FloatingActionButton", id: "df", icon: "add", label: "New", disabled: true),
          Widget.new("FloatingActionButton",
            id: "dfx",
            icon: "add",
            label: "New",
            extended: true,
            disabled: true
          )
        ])

      state = state(tree)

      for {id, name} <- [
            {"e", "Elevated"},
            {"t", "Text"},
            {"o", "Outlined"},
            {"i", "Delete"},
            {"f", "New"},
            {"fx", "New"}
          ] do
        assert_widget(state, id: id, role: :button, name: name, state: [disabled: false])
        assert_widget(state, id: "d" <> id, role: :button, name: name, state: [disabled: true])
      end
    end

    test "assert_accessible/2 passes for all five, enabled and disabled" do
      tree =
        Widget.new(
          "Column",
          [],
          for type <- @types, disabled <- [false, true] do
            bound(type, id: "#{type}-#{disabled}", disabled: disabled)
          end
        )

      assert accessibility_problems(state(tree)) == []
      assert_accessible(state(tree))
    end

    test "an IconButton with a blank label is :missing_name (4.1.2)" do
      tree =
        Widget.new("Column", [], [Widget.new("IconButton", id: "b", icon: "add", label: " ")])

      assert [%{reason: :missing_name, id: "b", wcag: ["4.1.2"]}] =
               accessibility_problems(state(tree))
    end

    test "icon-only buttons are named only by aria-label and their svg is aria-hidden (1.1.1)" do
      for tree <- [
            Widget.new("IconButton", icon: "delete", label: "Delete"),
            Widget.new("FloatingActionButton", icon: "delete", label: "Delete")
          ] do
        doc = Floki.parse_fragment!(html!(tree))
        assert Floki.attribute(doc, "button", "aria-label") == ["Delete"]
        assert Floki.attribute(doc, "svg", "aria-hidden") == ["true"]
        assert Floki.attribute(doc, "svg", "role") == []
        assert Floki.attribute(doc, "svg", "aria-label") == []
        assert doc |> Floki.filter_out("[aria-hidden=true]") |> Floki.text() == ""
        refute html!(tree) =~ "<title"
      end
    end

    test "an extended FAB's visible text equals its name and its icon is aria-hidden (2.5.3)" do
      html =
        html!(Widget.new("FloatingActionButton", icon: "add", label: "New note", extended: true))

      doc = Floki.parse_fragment!(html)
      assert Floki.attribute(doc, "button", "aria-label") == []
      assert Floki.attribute(doc, "svg", "aria-hidden") == ["true"]
      assert accessible_name(html) == "New note"
    end

    test "the text-label kinds are named by their text, with no ARIA (2.5.3)" do
      for type <- @label_types do
        html = html!(button(type, label: "Send"))
        assert accessible_name(html) == "Send"
        refute html =~ "aria-"
        refute html =~ "role="
      end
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
