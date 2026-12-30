defmodule LiveViewNative.UI.NavigationTest do
  # The pure rules of the app structure widgets (docs/adr/R-030.md):
  # selection state, item lookup, forged selections, references, focus after
  # a selection and Scaffold slots.
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.{Event, Navigation, Widget}

  doctest LiveViewNative.UI.Navigation

  defp item(type, value, opts \\ []),
    do: Widget.new(type, Keyword.merge([id: "i-#{value}", label: value, value: value], opts))

  defp tabs(selected) do
    Widget.new(
      "TabBar",
      [id: "tabs", label: "Sections", panel: "panel", selected: selected],
      [item("Tab", "a"), item("Tab", "b"), item("Tab", "c", disabled: true)]
    )
  end

  defp drawer(open, selected \\ nil) do
    Widget.new(
      "Drawer",
      [id: "drawer", label: "Menu", opener: "menu", open: open, selected: selected],
      [item("NavigationItem", "a"), item("NavigationItem", "b")]
    )
  end

  defp select(id, type, value),
    do: %Event{event: :on_select, widget_id: id, widget_type: type, value: value}

  describe "resolve/1" do
    test "marks the selected tab and the current item and nothing else" do
      assert Enum.map(Navigation.resolve(tabs("b")).children, & &1.props.selected) ==
               [false, true, false]

      bottom =
        Widget.new("BottomNavigationBar", [id: "bottom", label: "Main", selected: "a"], [
          item("NavigationItem", "a"),
          item("NavigationItem", "b", current: true)
        ])

      assert Enum.map(Navigation.resolve(bottom).children, & &1.props.current) == [true, false]
    end

    test "with no :selected nothing is marked, and it is idempotent" do
      resolved = Navigation.resolve(Widget.new("Column", [], [tabs(nil)]))

      assert Enum.map(hd(resolved.children).children, & &1.props.selected) == [
               false,
               false,
               false
             ]

      assert Navigation.resolve(resolved) == resolved
    end

    test "leaves items outside a bar unchanged" do
      tree = Widget.new("Column", [], [item("Tab", "a")])
      assert Navigation.resolve(tree) == tree
    end
  end

  describe "check_selection/2" do
    test "accepts an enabled item and rejects unknown, disabled and non-string values" do
      assert Navigation.check_selection(tabs("a"), "b") == :ok
      assert Navigation.check_selection(tabs("a"), "c") == {:error, :disabled}

      for value <- ["z", "", "A", nil, 1, %{}] do
        assert Navigation.check_selection(tabs("a"), value) == {:error, :invalid_value}
      end

      # A widget that is not a bar has no items.
      assert Navigation.check_selection(Widget.new("Column", [], []), "a") ==
               {:error, :invalid_value}
    end
  end

  describe "references/1" do
    test "names the panel by the selected tab, or the bar label when none is selected" do
      assert Navigation.references(tabs("b")).panels == %{
               "panel" => %{tab_id: "i-b", tab_label: "b", label: "Sections", tablist_id: "tabs"}
             }

      assert %{"panel" => %{tab_id: nil, tab_label: nil}} =
               Navigation.references(tabs(nil)).panels
    end

    test "records the opener of a closed and an open drawer" do
      assert Navigation.references(drawer(false)).openers == %{
               "menu" => %{drawer_id: "drawer", open: false}
             }

      assert Navigation.references(drawer(true)).openers == %{
               "menu" => %{drawer_id: "drawer", open: true}
             }
    end
  end

  describe "focus_target/3" do
    test "keeps focus on the pressed tab" do
      old = Widget.new("Column", [], [tabs("a")])
      new = Widget.new("Column", [], [tabs("b")])
      assert Navigation.focus_target(old, new, select("tabs", "TabBar", "b")) == "i-b"
    end

    test "goes to the opener when the drawer closed, because its items are not rendered" do
      old = Widget.new("Column", [], [Widget.new("IconButton", id: "menu"), drawer(true, "a")])
      new = Widget.new("Column", [], [Widget.new("IconButton", id: "menu"), drawer(false, "b")])
      assert Navigation.focus_target(old, new, select("drawer", "Drawer", "b")) == "menu"
    end

    test "stays on the item of a drawer that is still open" do
      old = Widget.new("Column", [], [Widget.new("IconButton", id: "menu"), drawer(true, "a")])
      new = Widget.new("Column", [], [Widget.new("IconButton", id: "menu"), drawer(true, "b")])
      assert Navigation.focus_target(old, new, select("drawer", "Drawer", "b")) == "i-b"
    end

    test "falls back to the bar, and gives nil when nothing is left" do
      old = Widget.new("Column", [], [tabs("a")])

      new =
        Widget.new("Column", [], [
          Widget.new("TabBar", [id: "tabs", label: "S", panel: "panel"], [])
        ])

      assert Navigation.focus_target(old, new, select("tabs", "TabBar", "b")) == "tabs"

      assert Navigation.focus_target(
               old,
               Widget.new("Column", [], []),
               select("tabs", "TabBar", "b")
             ) ==
               nil
    end

    test "for another widget it is the widget id when it is still there" do
      tree = Widget.new("Column", [], [Widget.new("Button", id: "go")])
      event = %Event{event: :on_press, widget_id: "go", widget_type: "Button"}
      assert Navigation.focus_target(tree, tree, event) == "go"
      assert Navigation.focus_target(tree, Widget.new("Column", [], []), event) == nil
    end
  end

  describe "slots/1" do
    test "sorts the children of a Scaffold and keeps the body in order" do
      bar = Widget.new("AppBar", title: "T")
      d = drawer(false)
      bottom = Widget.new("BottomNavigationBar", [id: "b", label: "Main"], [])
      fab = Widget.new("FloatingActionButton", id: "fab")
      one = Widget.new("Text", [], ["1"])
      two = Widget.new("Text", [], ["2"])

      scaffold = Widget.new("Scaffold", [], [fab, one, bottom, d, two, bar])

      assert Navigation.slots(scaffold) == %{
               app_bar: bar,
               drawer: d,
               body: [one, two],
               bottom_bar: bottom,
               fab: fab
             }
    end
  end
end
