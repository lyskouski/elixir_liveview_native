defmodule LiveViewNative.UI.Widgets.AppStructureTest do
  # Scaffold, AppBar, TabBar, Tab, BottomNavigationBar, Drawer and
  # NavigationItem (docs/adr/R-030.md): definitions, structure errors, exact
  # HTML, render errors, TestRenderer roles, names and states, accessibility
  # in every state, and the stylesheet.
  use ExUnit.Case, async: true
  use LiveViewNative.UI.Test

  alias LiveViewNative.UI.{
    Action,
    Contrast,
    HTMLRenderer,
    Icons,
    Theme,
    TestRenderer,
    Widget,
    WidgetDef,
    Widgets
  }

  alias LiveViewNative.UI.Action.Keymap

  @modules [
    Widgets.Scaffold,
    Widgets.AppBar,
    Widgets.TabBar,
    Widgets.Tab,
    Widgets.BottomNavigationBar,
    Widgets.Drawer,
    Widgets.NavigationItem
  ]

  # Builders

  defp text(t \\ "Body"), do: Widget.new("Text", [], [t])

  defp tab(value, opts \\ []) do
    Widget.new(
      "Tab",
      Keyword.merge([id: "tab-#{value}", label: String.capitalize(value), value: value], opts)
    )
  end

  defp item(value, opts \\ []) do
    Widget.new(
      "NavigationItem",
      Keyword.merge([label: String.capitalize(value), value: value], opts)
    )
  end

  defp tab_bar(props \\ [], tabs \\ [tab("profile"), tab("security")]) do
    Widget.new(
      "TabBar",
      Keyword.merge(
        [id: "tabs", label: "Sections", panel: "panel", events: [on_select: "pick"]],
        props
      ),
      tabs
    )
  end

  defp panel(children \\ [text()]), do: Widget.new("Column", [id: "panel"], children)

  defp bottom(props \\ [], items \\ [item("a"), item("b")]) do
    Widget.new(
      "BottomNavigationBar",
      Keyword.merge([id: "bottom", label: "Main", events: [on_select: "pick"]], props),
      items
    )
  end

  defp menu,
    do:
      Widget.new("IconButton",
        id: "menu",
        icon: "menu",
        label: "Menu",
        events: [on_press: "open"]
      )

  defp drawer(props \\ [], items \\ [item("a"), item("b")]) do
    Widget.new(
      "Drawer",
      Keyword.merge(
        [
          id: "drawer",
          label: "Menu",
          opener: "menu",
          events: [on_select: "pick", on_close: "close"]
        ],
        props
      ),
      items
    )
  end

  defp app_bar(children \\ []), do: Widget.new("AppBar", [title: "Settings"], children)

  defp scaffold(children), do: Widget.new("Scaffold", [], children)

  defp keymap(hotkey \\ "Alt+2") do
    {:ok, keymap} =
      Keymap.new([Action.new!(id: :security, label: "Security", hotkeys: %{web: hotkey})])

    keymap
  end

  defp validate(tree), do: WidgetDef.validate_tree(tree, Widgets.core())

  defp errors(tree) do
    assert {:error, errors} = validate(tree)
    errors
  end

  defp reasons(tree), do: tree |> errors() |> Enum.map(& &1.reason)

  defp html!(tree, opts \\ []) do
    case HTMLRenderer.render(tree, opts) do
      {:ok, state} -> HTMLRenderer.html(state)
      {:error, errors} -> flunk("render failed: #{inspect(errors)}")
    end
  end

  defp html_errors(tree, opts \\ []) do
    assert {:error, errors} = HTMLRenderer.render(tree, opts)
    errors
  end

  defp parse(html) do
    {:ok, doc} = Floki.parse_fragment(html)
    doc
  end

  defp test_state(tree, opts \\ []) do
    assert {:ok, state} = TestRenderer.render(tree, Keyword.put(opts, :defs, Widgets.core()))
    state
  end

  defp info(state, id), do: Enum.find(TestRenderer.accessibility(state), &(&1.id == id))

  defp info_type(state, type),
    do: Enum.find(TestRenderer.accessibility(state), &(&1.type == type))

  defp svg(name),
    do:
      ~s(<svg class="lvn-icon" viewBox="0 0 24 24" focusable="false" aria-hidden="true">) <>
        IO.iodata_to_binary(Icons.svg(name)) <> "</svg>"

  # A full shell: app bar with the opener, drawer, tabs over a panel, bottom bar, FAB.
  defp shell(opts \\ []) do
    scaffold([
      app_bar([menu()]),
      drawer(Keyword.get(opts, :drawer, [])),
      tab_bar(Keyword.get(opts, :tabs, selected: "profile")),
      panel(),
      bottom(Keyword.get(opts, :bottom, selected: "a")),
      Widget.new("FloatingActionButton",
        id: "fab",
        icon: "add",
        label: "New",
        events: [on_press: "new"]
      )
    ])
  end

  describe "definitions" do
    test "types, props, events and accessibility follow the ADR" do
      defs = Map.new(@modules, &{&1.__widget_def__().type, &1.__widget_def__()})

      assert Map.keys(defs) |> Enum.sort() ==
               ~w(AppBar BottomNavigationBar Drawer NavigationItem Scaffold Tab TabBar)

      props = fn type -> Enum.map(defs[type].props, &{&1.name, &1.required, &1.default}) end

      assert props.("Scaffold") == []
      assert props.("AppBar") == [{:title, true, nil}]

      assert props.("TabBar") == [
               {:label, true, nil},
               {:selected, false, nil},
               {:panel, true, nil}
             ]

      assert props.("Tab") == [
               {:label, true, nil},
               {:value, true, nil},
               {:icon, false, nil},
               {:disabled, false, false},
               {:action, false, nil},
               {:selected, false, false}
             ]

      assert props.("BottomNavigationBar") == [{:label, true, nil}, {:selected, false, nil}]

      assert props.("Drawer") == [
               {:label, true, nil},
               {:selected, false, nil},
               {:open, false, false},
               {:opener, false, nil},
               {:close_label, false, "Close menu"}
             ]

      assert props.("NavigationItem") == [
               {:label, true, nil},
               {:value, true, nil},
               {:icon, false, nil},
               {:disabled, false, false},
               {:action, false, nil},
               {:current, false, false}
             ]

      assert Map.keys(defs["TabBar"].events) == [:on_select]
      assert Map.keys(defs["BottomNavigationBar"].events) == [:on_select]
      assert Map.keys(defs["Drawer"].events) |> Enum.sort() == [:on_close, :on_select]

      roles = Map.new(defs, fn {type, d} -> {type, d.accessibility.role} end)

      assert roles == %{
               "Scaffold" => :generic,
               "AppBar" => :banner,
               "TabBar" => :tablist,
               "Tab" => :tab,
               "BottomNavigationBar" => :navigation,
               "Drawer" => :navigation,
               "NavigationItem" => :button
             }
    end

    test "each moduledoc has an Accessibility section and points at the ADR" do
      for module <- @modules do
        {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(module)
        assert doc =~ "## Accessibility", inspect(module)
        assert doc =~ "docs/adr/R-030.md", inspect(module)
      end
    end

    test "Widgets moduledoc lists each and points at the ADR" do
      {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(Widgets)
      for module <- @modules, do: assert(doc =~ inspect(module))
      assert doc =~ "docs/adr/R-030.md"
      assert doc =~ "R-031 to R-034"
    end

    test "WidgetDef knows the roles :banner and :main and the state :current" do
      assert {:ok, _} =
               validate(scaffold([app_bar(), text()]))

      {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(WidgetDef)
      assert doc =~ ":banner"
      assert doc =~ ":main"
      assert doc =~ ":current"
    end

    test "no platform term in the seven widget files" do
      for module <- @modules do
        source = module.__info__(:compile)[:source] |> List.to_string() |> File.read!()
        # The moduledocs show the Web output, as every widget's does; the
        # code itself must not name a native platform.
        refute source =~ ~r/SwiftUI|Jetpack/, inspect(module)
      end
    end
  end

  describe "structure errors (validate_tree/2)" do
    test "trees without the new widgets validate exactly as before" do
      old_core = Widgets.core() -- @modules

      for tree <- LiveViewNative.UI.WidgetTreeGen.core_trees(30, 200) do
        assert validate(tree) == WidgetDef.validate_tree(tree, old_core)
        assert {:ok, _} = validate(tree)
      end
    end

    test "a valid shell passes" do
      assert {:ok, _} = validate(shell())
      assert {:ok, _} = validate(shell(drawer: [open: true, selected: "b"]))
    end

    test "a blank title, label or value is :blank_prop" do
      for blank <- ["", "  "] do
        assert :blank_prop in reasons(
                 scaffold([Widget.new("AppBar", [title: blank], []), text()])
               )

        assert :blank_prop in reasons(Widget.new("Column", [], [tab_bar(label: blank), panel()]))

        assert :blank_prop in reasons(
                 Widget.new("Column", [], [tab_bar([], [tab("a", label: blank)]), panel()])
               )

        assert :blank_prop in reasons(
                 Widget.new("Column", [], [tab_bar([], [tab("a", value: blank)]), panel()])
               )

        assert :blank_prop in reasons(bottom(label: blank))
        assert :blank_prop in reasons(bottom([], [item("a", label: blank), item("b")]))
        assert :blank_prop in reasons(bottom([], [item("a", value: blank), item("b")]))

        assert :blank_prop in reasons(
                 Widget.new("Column", [], [menu(), drawer(close_label: blank)])
               )
      end

      [error] = errors(scaffold([Widget.new("AppBar", [title: ""], []), text()]))
      assert error.path == [0]
      assert error.message =~ "widget at path [0]: "
    end

    test "a Tab outside a TabBar and a NavigationItem outside its bars are :misplaced_item" do
      assert [%{reason: :misplaced_item, path: [0]}] =
               errors(Widget.new("Column", [], [tab("a")]))

      assert [%{reason: :misplaced_item, path: [0]}] =
               errors(Widget.new("Row", [], [item("a")]))

      # A NavigationItem in a TabBar is not one of its tabs.
      reasons = reasons(Widget.new("Column", [], [tab_bar([], [tab("a"), item("b")]), panel()]))
      assert :misplaced_item in reasons or :invalid_child in reasons
    end

    test "duplicate item values are :duplicate_value with the first path" do
      [error] = errors(bottom([], [item("a"), item("a")]))
      assert error.reason == :duplicate_value
      assert error.path == [1]
      assert error.first_path == [0]

      assert :duplicate_value in reasons(
               Widget.new("Column", [], [tab_bar([], [tab("a"), tab("a", id: "tab-a2")]), panel()])
             )

      assert :duplicate_value in reasons(
               Widget.new("Column", [], [menu(), drawer([], [item("a"), item("a")])])
             )
    end

    test "a :selected that matches no item is :unknown_selected" do
      assert [%{reason: :unknown_selected}] = errors(bottom(selected: "zzz"))

      assert [%{reason: :unknown_selected}] =
               errors(Widget.new("Column", [], [tab_bar(selected: "zzz"), panel()]))

      assert [%{reason: :unknown_selected}] =
               errors(Widget.new("Column", [], [menu(), drawer(selected: "zzz")]))
    end

    test "a BottomNavigationBar needs 2 to 5 items" do
      assert [%{reason: :too_few_items}] = errors(bottom([], [item("a")]))
      assert {:ok, _} = validate(bottom([], Enum.map(~w(a b c d e), &item/1)))
      assert [%{reason: :too_many_items}] = errors(bottom([], Enum.map(~w(a b c d e f), &item/1)))
    end

    test "a TabBar and a Drawer need at least one item" do
      assert :too_few_items in reasons(Widget.new("Column", [], [tab_bar([], []), panel()]))
      assert :too_few_items in reasons(Widget.new("Column", [], [menu(), drawer([], [])]))
    end

    test "two of a slot type in one Scaffold are :duplicate_slot" do
      fab = fn id ->
        Widget.new("FloatingActionButton",
          id: id,
          icon: "add",
          label: "New",
          events: [on_press: "new"]
        )
      end

      cases = [
        [app_bar(), app_bar(), text()],
        [bottom(), bottom(id: "bottom2"), text()],
        [menu(), drawer(), drawer(id: "drawer2"), text()],
        [fab.("f1"), fab.("f2"), text()]
      ]

      for children <- cases do
        errors = errors(scaffold(children))

        assert [%{reason: :duplicate_slot} = error] =
                 Enum.filter(errors, &(&1.reason == :duplicate_slot))

        assert is_list(error.first_path)
      end
    end

    test "a Scaffold inside a Scaffold is :nested_scaffold" do
      inner = scaffold([text()])
      assert :nested_scaffold in reasons(scaffold([Widget.new("Column", [], [inner])]))
    end

    test "a Scaffold with nothing in its body is :empty_body" do
      assert [%{reason: :empty_body}] = errors(scaffold([app_bar()]))
    end

    test "a TabBar whose :panel is not in the tree is :unknown_panel" do
      assert [%{reason: :unknown_panel, field: :props}] = errors(tab_bar(panel: "nowhere"))
    end

    test "a panel that is the bar itself or not a generic container is :invalid_panel" do
      assert :invalid_panel in reasons(tab_bar(panel: "tabs"))

      assert :invalid_panel in reasons(
               Widget.new("Column", [], [
                 tab_bar(),
                 Widget.new("Button", id: "panel", label: "X", events: [on_press: "x"])
               ])
             )
    end

    test "a Drawer opener that is not a pressable button is :unknown_opener" do
      assert [%{reason: :unknown_opener}] = errors(drawer())

      assert [%{reason: :unknown_opener}] =
               errors(
                 Widget.new("Column", [], [Widget.new("Text", [id: "menu"], ["Menu"]), drawer()])
               )
    end
  end

  describe "exact HTML" do
    test "a Scaffold puts its slots in DOM order and its body in one <main>" do
      html = html!(scaffold([text("Hi"), app_bar(), bottom()]))

      assert html ==
               ~s(<div class="lvn-scaffold">) <>
                 ~s(<header class="lvn-app-bar"><h1 class="lvn-app-bar__title">Settings</h1></header>) <>
                 ~s(<main class="lvn-scaffold__body">#{html!(text("Hi"))}</main>) <>
                 html!(bottom()) <>
                 "</div>"

      assert [_] = Floki.find(parse(html), "main")
    end

    test "the full shell is app bar, drawer, body, bottom bar, FAB" do
      html = html!(shell(drawer: [open: true]))

      order =
        html
        |> parse()
        |> Floki.find(".lvn-scaffold > *")
        |> Enum.map(fn node ->
          node |> Floki.attribute("class") |> hd() |> String.split() |> hd()
        end)

      assert order ==
               ~w(lvn-app-bar lvn-drawer lvn-scaffold__body lvn-bottom-nav lvn-scaffold__fab)
    end

    test "an AppBar is a <header> with an <h1> title and its actions after it" do
      assert html!(app_bar()) ==
               ~s(<header class="lvn-app-bar"><h1 class="lvn-app-bar__title">Settings</h1></header>)

      assert html!(Widget.new("AppBar", [title: "A & B"], [])) =~ "A &amp; B</h1>"

      html = html!(Widget.new("Column", [], [app_bar([menu()]), drawer()]))
      [header] = Floki.find(parse(html), "header")
      assert Floki.find(header, "h1") |> Floki.text() == "Settings"
      assert [_] = Floki.find(header, ".lvn-app-bar__actions > button#menu")
    end

    test "a TabBar renders a tablist of native tab buttons and labels the panel" do
      tree = Widget.new("Column", [], [tab_bar(selected: "profile"), panel()])
      html = html!(tree)

      assert html ==
               ~s(<div class="lvn-column">) <>
                 ~s(<div id="tabs" class="lvn-tab-bar" role="tablist" aria-label="Sections" phx-hook="LvnTabs">) <>
                 ~s(<button id="tab-profile" class="lvn-tab lvn-tab--selected" type="button" role="tab" tabindex="0" value="profile" aria-selected="true" aria-controls="panel" phx-click="pick" phx-value-lvn_widget="tabs" phx-value-lvn_event="on_select"><span class="lvn-tab__label">Profile</span></button>) <>
                 ~s(<button id="tab-security" class="lvn-tab" type="button" role="tab" tabindex="0" value="security" aria-selected="false" aria-controls="panel" phx-click="pick" phx-value-lvn_widget="tabs" phx-value-lvn_event="on_select"><span class="lvn-tab__label">Security</span></button>) <>
                 "</div>" <>
                 ~s(<div id="panel" class="lvn-column" role="tabpanel" aria-labelledby="tab-profile" tabindex="0">) <>
                 html!(text()) <>
                 "</div></div>"
    end

    test "exactly one tab is selected and every tab controls the panel" do
      doc =
        parse(
          html!(
            Widget.new("Column", [], [
              tab_bar([selected: "security"], [tab("a"), tab("security"), tab("c")]),
              panel()
            ])
          )
        )

      assert [sel] = Floki.find(doc, ~s([role="tab"][aria-selected="true"]))
      assert Floki.attribute(sel, "id") == ["tab-security"]
      assert length(Floki.find(doc, ~s([role="tab"][aria-selected="false"]))) == 2

      assert Floki.attribute(doc, ~s([role="tab"]), "aria-controls") == [
               "panel",
               "panel",
               "panel"
             ]

      assert [panel] = Floki.find(doc, ~s([role="tabpanel"]))
      assert Floki.attribute(panel, "aria-labelledby") == ["tab-security"]
    end

    test "with no tab selected the panel is named by the bar's label" do
      doc = parse(html!(Widget.new("Column", [], [tab_bar(), panel()])))
      [panel] = Floki.find(doc, ~s([role="tabpanel"]))
      assert Floki.attribute(panel, "aria-label") == ["Sections"]
      assert Floki.attribute(panel, "aria-labelledby") == []
      assert Floki.find(doc, ~s([aria-selected="true"])) == []
    end

    test "with JS off every enabled tab is a Tab stop; a disabled tab has no tabindex and no phx-*" do
      doc =
        parse(
          html!(
            Widget.new("Column", [], [
              tab_bar([], [tab("a"), tab("b", disabled: true), tab("c")]),
              panel()
            ])
          )
        )

      assert Floki.attribute(doc, "#tab-a", "tabindex") == ["0"]
      assert Floki.attribute(doc, "#tab-c", "tabindex") == ["0"]
      [off] = Floki.find(doc, "#tab-b")
      assert Floki.attribute(off, "tabindex") == []
      assert Floki.attribute(off, "disabled") != []
      assert Floki.attribute(off, "phx-click") == []

      # Every tab and every item is a native <button>.
      for {tag, _, _} <- Floki.find(doc, ~s([role="tab"])), do: assert(tag == "button")
    end

    test "a BottomNavigationBar is a <nav> of native buttons with one current item" do
      assert html!(bottom(selected: "b")) ==
               ~s(<nav id="bottom" class="lvn-bottom-nav" aria-label="Main">) <>
                 ~s(<button class="lvn-nav-item" type="button" value="a" phx-click="pick" phx-value-lvn_widget="bottom" phx-value-lvn_event="on_select"><span class="lvn-nav-item__label">A</span></button>) <>
                 ~s(<button class="lvn-nav-item lvn-nav-item--current" type="button" value="b" aria-current="page" phx-click="pick" phx-value-lvn_widget="bottom" phx-value-lvn_event="on_select"><span class="lvn-nav-item__label">B</span></button>) <>
                 "</nav>"

      doc = parse(html!(bottom([selected: "c"], [item("a"), item("b"), item("c")])))
      assert [current] = Floki.find(doc, ~s([aria-current="page"]))
      assert Floki.attribute(current, "value") == ["c"]
      assert Floki.attribute(current, "class") == ["lvn-nav-item lvn-nav-item--current"]
      for {tag, _, _} <- Floki.find(doc, ".lvn-nav-item"), do: assert(tag == "button")
    end

    test "an icon is aria-hidden and the label stays the accessible name" do
      doc = parse(html!(bottom([], [item("a", icon: "home"), item("b", icon: "person")])))

      for button <- Floki.find(doc, "button") do
        assert [svg] = Floki.find(button, "svg")
        assert Floki.attribute(svg, "aria-hidden") == ["true"]
        assert Floki.attribute(svg, "focusable") == ["false"]
        assert [_] = Floki.find(button, ".lvn-nav-item__label")
      end

      assert html!(bottom([], [item("a", icon: "home"), item("b")])) =~
               ~s(phx-value-lvn_event="on_select">#{svg("home")}<span class="lvn-nav-item__label">A</span></button>)

      tab_html =
        html!(Widget.new("Column", [], [tab_bar([], [tab("a", icon: "person")]), panel()]))

      assert tab_html =~ ~s(#{svg("person")}<span class="lvn-tab__label">A</span>)
    end

    test "a closed Drawer renders nothing; the opener says collapsed" do
      html = html!(Widget.new("Column", [], [menu(), drawer()]))
      refute html =~ "drawer\""
      refute html =~ "lvn-drawer"
      [menu] = Floki.find(parse(html), "#menu")
      assert Floki.attribute(menu, "aria-expanded") == ["false"]
      assert Floki.attribute(menu, "aria-controls") == []

      # Nothing hidden either: the closed drawer is not in the page at all,
      # so the Column holds the opener only.
      assert [{"div", _, [{"button", _, _}]}] = parse(html)

      assert Floki.find(parse(html), "[hidden], [aria-hidden]")
             |> Enum.reject(&match?({"svg", _, _}, &1)) == []
    end

    test "an open Drawer is a <nav> with the close button first and the opener expanded" do
      tree = Widget.new("Column", [], [menu(), drawer(open: true, selected: "b")])
      html = html!(tree)

      assert html =~
               ~s(<nav id="drawer" class="lvn-drawer" aria-label="Menu" data-lvn-opener="menu" phx-hook="LvnDrawer">) <>
                 ~s(<button class="lvn-drawer__close" type="button" phx-click="close" phx-value-lvn_widget="drawer" phx-value-lvn_event="on_close">Close menu</button>) <>
                 ~s(<button class="lvn-nav-item" type="button" value="a" phx-click="pick" phx-value-lvn_widget="drawer" phx-value-lvn_event="on_select"><span class="lvn-nav-item__label">A</span></button>) <>
                 ~s(<button class="lvn-nav-item lvn-nav-item--current" type="button" value="b" aria-current="page" phx-click="pick" phx-value-lvn_widget="drawer" phx-value-lvn_event="on_select"><span class="lvn-nav-item__label">B</span></button>) <>
                 "</nav>"

      [menu] = Floki.find(parse(html), "#menu")
      assert Floki.attribute(menu, "aria-expanded") == ["true"]
      assert Floki.attribute(menu, "aria-controls") == ["drawer"]

      assert html!(Widget.new("Column", [], [menu(), drawer(open: true, close_label: "Hide")])) =~
               ">Hide</button>"
    end

    test "an item with an action shows aria-keyshortcuts and the visible hint" do
      tree =
        Widget.new("Column", [], [
          tab_bar([], [tab("profile"), tab("security", action: "security")]),
          panel()
        ])

      [tab] = Floki.find(parse(html!(tree, keymap: keymap())), "#tab-security")
      assert Floki.attribute(tab, "aria-keyshortcuts") == ["Alt+2"]
      assert [kbd] = Floki.find(tab, "kbd.lvn-hotkey")
      assert Floki.attribute(kbd, "aria-hidden") == ["true"]

      bottom_html =
        html!(bottom([], [item("a"), item("security", action: "security")]), keymap: keymap())

      assert bottom_html =~ ~s(aria-keyshortcuts="Alt+2")
    end

    test "a keymap that turns the action's hotkey off removes it" do
      tree =
        Widget.new("Column", [], [
          tab_bar([], [tab("profile"), tab("security", action: "security")]),
          panel()
        ])

      {:ok, off} = Keymap.disable(keymap(), :security, :web)
      html = html!(tree, keymap: off)
      refute html =~ "aria-keyshortcuts"
      refute html =~ "lvn-hotkey"

      # A single-character hotkey is removed by disable_single_character/1 (2.1.4).
      single = Keymap.disable_single_character(keymap("2"))
      refute html!(tree, keymap: single) =~ "aria-keyshortcuts"
      assert html!(tree, keymap: keymap("2")) =~ ~s(aria-keyshortcuts="2")
    end
  end

  describe "render errors" do
    test "a TabBar or a Drawer without an id is :missing_id" do
      no_id = %{tab_bar() | id: nil}

      assert Enum.any?(
               html_errors(Widget.new("Column", [], [no_id, panel()])),
               &(&1.reason == :missing_id)
             )

      no_drawer_id = %{drawer() | id: nil}

      assert Enum.any?(
               html_errors(Widget.new("Column", [], [menu(), no_drawer_id])),
               &(&1.reason == :missing_id)
             )
    end

    test "a Drawer without on_close is :drawer_without_on_close" do
      tree = Widget.new("Column", [], [menu(), drawer(events: [on_select: "pick"])])
      assert Enum.any?(html_errors(tree), &(&1.reason == :drawer_without_on_close))
    end

    test "an item with an action under a bar without on_select is :action_without_on_select" do
      tree = bottom([events: []], [item("a"), item("security", action: "security")])

      assert [%{reason: :action_without_on_select, path: [1]}] =
               html_errors(tree, keymap: keymap())
    end

    test "an unknown or duplicate item action is rejected as for buttons" do
      tree = bottom([], [item("a", action: "nope"), item("b")])
      assert Enum.any?(html_errors(tree, keymap: keymap()), &(&1.reason == :unknown_action))

      dup = bottom([], [item("a", action: "security"), item("b", action: "security")])
      assert Enum.any?(html_errors(dup, keymap: keymap()), &(&1.reason == :duplicate_action))
    end
  end

  describe "TestRenderer roles, names and states (1.3.1, 4.1.2)" do
    setup do
      state = test_state(shell(drawer: [open: true, selected: "b"], bottom: [selected: "b"]))
      %{state: state}
    end

    test "Scaffold is :generic and AppBar is a :banner named by its title", %{state: state} do
      assert %{role: :generic} = info_type(state, "Scaffold")
      assert %{role: :banner, name: "Settings"} = info_type(state, "AppBar")
    end

    test "TabBar is a :tablist named by its label; tabs have selected and disabled", %{
      state: state
    } do
      assert %{role: :tablist, name: "Sections"} = info(state, "tabs")
      assert %{role: :tab, name: "Profile", state: tab_state} = info(state, "tab-profile")
      assert tab_state[:selected] == true
      assert tab_state[:disabled] == false
      assert info(state, "tab-security").state[:selected] == false
    end

    test "the panel is a :tabpanel named by the selected tab", %{state: state} do
      assert %{role: :tabpanel, name: "Profile"} = info(state, "panel")
    end

    test "bars are :navigation named by their label; items are buttons with current", %{
      state: state
    } do
      assert %{role: :navigation, name: "Main"} = info(state, "bottom")
      assert %{role: :navigation, name: "Menu"} = info(state, "drawer")

      items =
        state
        |> TestRenderer.accessibility()
        |> Enum.filter(&(&1.type == "NavigationItem"))

      assert Enum.all?(items, &(&1.role == :button))

      assert Enum.map(items, &{&1.name, &1.state[:current]}) == [
               {"A", false},
               {"B", true},
               {"A", false},
               {"B", true}
             ]
    end

    test "the opener reports expanded", %{state: state} do
      assert info(state, "menu").state[:expanded] == true
      closed = test_state(shell())
      assert info(closed, "menu").state[:expanded] == false
    end

    test "assert_widget/2 reads the new roles and states", %{state: state} do
      assert_widget(state,
        id: "tab-profile",
        role: :tab,
        name: "Profile",
        state: [selected: true, disabled: false]
      )

      assert_widget(state, id: "tabs", role: :tablist, name: "Sections")
    end
  end

  describe "assert_accessible/2 in every state" do
    test "passes for selected, unselected, disabled, drawer open and closed, with and without icons" do
      variants = [
        shell(),
        shell(drawer: [open: true]),
        shell(
          drawer: [open: true, selected: "a"],
          tabs: [selected: "security"],
          bottom: [selected: "b"]
        ),
        shell(tabs: [], bottom: []),
        scaffold([
          app_bar([menu()]),
          drawer([open: true], [item("a", icon: "home"), item("b", disabled: true)]),
          tab_bar([selected: "a"], [
            tab("a", icon: "person"),
            tab("b", disabled: true, icon: "lock")
          ]),
          panel(),
          bottom([selected: "a"], [
            item("a", icon: "home"),
            item("b", icon: "person", disabled: true)
          ])
        ])
      ]

      for tree <- variants do
        assert assert_accessible(test_state(tree)) == test_state(tree)
        assert assert_accessible(test_state(tree), keymap: keymap())
      end
    end
  end

  describe "stylesheet (1.4.1, 1.4.3, 1.4.4, 1.4.10, 1.4.11, 2.4.7)" do
    setup do
      %{css: File.read!(HTMLRenderer.stylesheet_path())}
    end

    defp rule(css, selector) do
      pattern = ~r/(?:^|\n)#{Regex.escape(selector)}\s*\{([^}]*)\}/

      case Regex.run(pattern, css, capture: :all_but_first) do
        [body] -> body
        nil -> flunk("no rule for #{selector}")
      end
    end

    defp block(css) do
      [_, rest] = String.split(css, "App structure (R-030", parts: 2)
      [block | _] = String.split(rest, "Reduced motion", parts: 2)
      block
    end

    test "tabs, items and the close button share the focus-visible ring", %{css: css} do
      body =
        rule(
          css,
          ".lvn-tab:focus-visible,\n.lvn-nav-item:focus-visible,\n.lvn-drawer__close:focus-visible"
        )

      assert body =~ ~r/outline:\s*2px solid var\(--lvn-color-focus\);/
    end

    # Audit R-035 (2.4.7): the panel is focusable (tabindex="0") but had no
    # focus-visible rule, because it has no class of its own.
    test "the focusable tab panel has a focus-visible ring", %{css: css} do
      doc =
        Floki.parse_fragment!(
          html!(Widget.new("Column", [], [tab_bar(selected: "profile"), panel()]))
        )

      assert [_] = Floki.find(doc, ~s(#panel[role="tabpanel"][tabindex="0"]))

      body = rule(css, ~s([role="tabpanel"][tabindex="0"]:focus-visible))
      assert body =~ ~r/outline:\s*2px solid var\(--lvn-color-focus\);/
    end

    test "the selected tab and the current item have an indicator and bold text", %{css: css} do
      for selector <- [".lvn-tab--selected", ".lvn-nav-item--current"] do
        body = rule(css, selector)
        assert body =~ ~r/font-weight:\s*700;/, selector
        assert body =~ ~r/border-block-end-color:\s*var\(--lvn-color-primary\);/, selector
      end

      assert rule(css, ".lvn-tab,\n.lvn-nav-item") =~ ~r/border-block-end:\s*3px solid/
    end

    test "the bars wrap, sizes are relative and no text container has a fixed height", %{css: css} do
      block = block(css)

      for selector <- [".lvn-app-bar", ".lvn-app-bar__actions", ".lvn-tab-bar", ".lvn-bottom-nav"] do
        assert rule(css, selector) =~ ~r/flex-wrap:\s*wrap;/, selector
      end

      refute block =~ ~r/(^|[\s;{])height\s*:/
      refute block =~ ~r/font-size:\s*[\d.]+px/
      assert rule(css, ".lvn-app-bar__title") =~ "var(--lvn-text-title-size)"
    end

    test "colors come only from --lvn-color-* tokens", %{css: css} do
      block = block(css)
      refute block =~ ~r/#[0-9a-fA-F]{3,6}\b/
      refute block =~ ~r/rgba?\(/

      used =
        Regex.scan(~r/var\((--lvn-color-[a-z-]+)\)/, block)
        |> Enum.map(&List.last/1)
        |> Enum.uniq()
        |> Enum.sort()

      assert used ==
               ~w(--lvn-color-background --lvn-color-border --lvn-color-focus --lvn-color-primary --lvn-color-surface --lvn-color-text)
    end

    test "the tokens it uses reach the contrast minimums in the light and dark themes" do
      for variant <- [:light, :dark] do
        c = Theme.effective_colors(%Theme{}, variant)

        # Item, title and close button text on the bar and page backgrounds (1.4.3).
        for bg <- [c.background, c.surface] do
          assert Contrast.ratio(c.text, bg) >= 4.5, "#{variant} text on #{bg}"
          # Indicator and icon pill, focus ring and bar borders (1.4.11).
          assert Contrast.ratio(c.primary, bg) >= 3.0, "#{variant} indicator on #{bg}"
          assert Contrast.ratio(c.focus, bg) >= 3.0, "#{variant} focus on #{bg}"
          assert Contrast.ratio(c.border, bg) >= 3.0, "#{variant} border on #{bg}"
        end
      end
    end

    test "the current item's icon pill is outlined and keeps the icon color", %{css: css} do
      body = rule(css, ".lvn-nav-item--current .lvn-icon")
      assert body =~ ~r/border:\s*0\.1875rem solid var\(--lvn-color-primary\);/
      refute body =~ ~r/(^|[\s;])color\s*:/
      refute body =~ "background"
    end
  end
end
