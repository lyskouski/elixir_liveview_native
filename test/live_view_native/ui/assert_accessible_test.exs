defmodule LiveViewNative.UI.AssertAccessibleTest do
  # Not async: the LiveViews run under the shared test endpoint, as in
  # test/live_view_native/ui/test_test.exs. See docs/adr/R-062.md.
  use ExUnit.Case, async: false
  use LiveViewNative.UI.Test

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias LiveViewNative.UI.{Action, TestRenderer, TestWidgets, Widget, WidgetTreeGen, Widgets}
  alias LiveViewNative.UI.Action.Keymap
  alias LiveViewNativeTest.UI.{ConflictKeymapAppLive, HotkeyAppLive, TextInputAppLive}

  @endpoint LiveViewNativeTest.Endpoint

  @problem_keys [:id, :message, :path, :reason, :type, :wcag]

  setup do
    conn =
      build_conn()
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.put_req_header("accept", "text/html")

    {:ok, conn: conn}
  end

  defp state(tree, defs \\ Widgets.core()) do
    {:ok, state} = TestRenderer.render(tree, defs: defs)
    state
  end

  defp reasons(problems), do: Enum.map(problems, & &1.reason)

  defp keymap(hotkeys) do
    {:ok, keymap} = Keymap.new([Action.new!(id: :act, label: "Act", hotkeys: hotkeys)])
    keymap
  end

  defp column(children), do: Widget.new("Column", [], children)

  describe "API and targets" do
    test "use imports every arity, callable without the module name" do
      state = state(Widget.new("Text", [id: "t"], ["Hi"]))

      assert assert_accessible(state) === state
      assert assert_accessible(state, []) === state
      assert accessibility_problems(state) == []
      assert accessibility_problems(state, keymap: nil) == []
    end

    test "returns the target itself for a passing view and renderer state", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/counter")
      assert assert_accessible(view) === view

      state = state(column([Widget.new("Button", id: "ok", label: "OK")]))
      assert assert_accessible(state) === state
    end

    test "a failing target raises one AssertionError with one line per problem" do
      tree =
        column([
          Widget.new("Button", id: "b", label: "  "),
          Widget.new("LongPress", label: "Hold", events: [on_long_press: "hold"])
        ])

      state = state(tree, Widgets.core() ++ [TestWidgets.LongPress])

      error = assert_raise ExUnit.AssertionError, fn -> assert_accessible(state) end
      [header | lines] = String.split(error.message, "\n")

      assert header == "assert_accessible/1 found 2 problem(s):"
      assert length(lines) == 2

      [name_line, pointer_line] = lines
      assert name_line =~ ":missing_name"
      assert name_line =~ ~s("b")
      assert name_line =~ "(Button)"
      assert name_line =~ "WCAG 4.1.2"

      assert pointer_line =~ ":pointer_only"
      assert pointer_line =~ "path [1]"
      assert pointer_line =~ "(LongPress)"
      assert pointer_line =~ "WCAG 2.1.1, 2.5.1"
    end

    test "/2 raises with the same header" do
      state = state(Widget.new("Button", id: "b", label: ""))

      error = assert_raise ExUnit.AssertionError, fn -> assert_accessible(state, keymap: nil) end
      assert error.message =~ ~r/\Aassert_accessible\/1 found 1 problem\(s\):\n  :missing_name/
    end

    test "accessibility_problems/1 returns maps with the six keys in the documented order" do
      tree =
        column([
          Widget.new("Button", id: "b", label: ""),
          Widget.new("Stepper", id: "s", events: [on_change: "step"])
        ])

      state = state(tree, Widgets.core() ++ [TestWidgets.Stepper])
      problems = accessibility_problems(state, keymap: keymap(%{web: "Escape"}))

      assert Enum.all?(problems, &(&1 |> Map.keys() |> Enum.sort() == @problem_keys))

      assert [
               %{reason: :missing_name, id: "b", path: [0], type: "Button", wcag: ["4.1.2"]},
               %{reason: :missing_role, id: "s", path: [1], type: "Stepper"},
               %{reason: :pointer_only, id: "s", path: [1], type: "Stepper"},
               %{reason: :hotkey_conflict, id: nil, path: nil, type: nil, message: message}
             ] = problems

      assert message =~ ":web hotkey Escape of :act"
    end

    test "an atom target raises ArgumentError" do
      error = assert_raise ArgumentError, fn -> assert_accessible(:foo) end
      assert error.message =~ ":foo"
      assert_raise ArgumentError, fn -> accessibility_problems(:foo) end
    end

    test "a view of a LiveView that does not use LiveViewNative.UI.App raises", %{conn: conn} do
      {:ok, view, _markup} = live(conn, "/thermo", _format: :gameboy)

      error = assert_raise ArgumentError, fn -> assert_accessible(view) end
      assert error.message =~ "LiveViewNativeTest.ThermostatLive"
    end

    test "a renderer state rendered without :defs raises" do
      {:ok, state} = TestRenderer.render(Widget.new("Text", [], ["Hi"]), [])

      assert_raise ArgumentError, ~r/needs widget definitions/, fn -> assert_accessible(state) end
    end

    test "an unknown option raises" do
      state = state(Widget.new("Text", [], ["Hi"]))

      assert_raise ArgumentError, ~r/unknown option :foo/, fn ->
        assert_accessible(state, foo: 1)
      end

      assert_raise ArgumentError, ~r/keyword list/, fn -> assert_accessible(state, :foo) end
    end

    test "keymap: :bad raises" do
      state = state(Widget.new("Text", [], ["Hi"]))

      assert_raise ArgumentError, ~r/keymap: to be/, fn ->
        assert_accessible(state, keymap: :bad)
      end
    end

    test "keymap: together with a view raises", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/hotkeys")

      assert_raise ArgumentError, ~r/own keymap/, fn -> assert_accessible(view, keymap: nil) end

      assert_raise ArgumentError, ~r/own keymap/, fn ->
        accessibility_problems(view, keymap: HotkeyAppLive.default_keymap())
      end
    end
  end

  describe "every existing widget and output passes" do
    test "core widget trees" do
      text = Widget.new("Text", [], ["Hi"])
      button = Widget.new("Button", id: "ok", label: "OK")

      trees = [
        Widget.new("Column"),
        Widget.new("Column", [], ["Hi", button]),
        Widget.new("Row"),
        Widget.new("Row", [], [text, button]),
        Widget.new("Row", [], ["Hi", button]),
        Widget.new("Column", [], [text, "loose text"]),
        text,
        Widget.new("Text"),
        button,
        Widget.new("Button", id: "d", label: "Off", disabled: true),
        Widget.new("Button", id: "o", label: "Outlined", variant: :outlined),
        Widget.new("Button", id: "w", label: "Wide", width: 120),
        Widget.new("Button", id: "p", label: "Press", events: [on_press: "p"]),
        Widget.new("Button", id: "pd", label: "Off", disabled: true, events: [on_press: "p"])
      ]

      for tree <- trees do
        state = state(tree)
        assert assert_accessible(state) === state
      end
    end

    test "a Stack with a Text and a Positioned bound Button, and a Wrap of keyed Buttons" do
      press = Widget.new("Button", id: "fab", label: "Add", events: [on_press: "add"])

      stack =
        Widget.new("Stack", [alignment: :bottom_end], [
          Widget.new("Text", [], ["Notes"]),
          Widget.new("Positioned", [bottom: 16, end: 16], [press])
        ])

      wrap =
        Widget.new(
          "Wrap",
          [spacing: 8, run_spacing: 4],
          Enum.map(~w(a b c), &Widget.new("Button", id: &1, label: String.upcase(&1)))
        )

      for tree <- [stack, wrap, Widget.new("Column", [], [stack, wrap])] do
        state = state(tree)
        assert accessibility_problems(state) == []
        assert assert_accessible(state) === state
      end
    end

    test "a Button with an action and a keymap, and a Field with on_change" do
      button =
        Widget.new("Button",
          id: "save",
          label: "Save",
          action: "save",
          events: [on_press: "save"]
        )

      assert_accessible(state(button), keymap: HotkeyAppLive.default_keymap())

      field = Widget.new("Field", id: "f", label: "Name", events: [on_change: "name"])
      assert_accessible(state(field, [TestWidgets.Field]))
    end

    test "200 generated core trees" do
      for tree <- WidgetTreeGen.core_trees(62, 200) do
        state = state(tree)
        assert accessibility_problems(state) == [], inspect(tree)
      end
    end

    test "role and name agree with assert_widget/2 on generated trees" do
      for tree <- WidgetTreeGen.core_trees(63, 20),
          info <- TestRenderer.accessibility(state(tree)),
          info.id != nil do
        assert_widget(state(tree), id: info.id, role: info.role, name: info.name)
      end
    end

    test "the routed UI App views", %{conn: conn} do
      for path <- ["/ui/counter", "/ui/lvn", "/ui/hotkeys", "/ui/redirect"] do
        {:ok, view, _html} = live(conn, path)
        assert accessibility_problems(view) == [], path
        assert assert_accessible(view) === view
      end
    end

    test "/ui/counter after a tap", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/counter")

      view
      |> tap("inc")
      |> assert_accessible()
      |> assert_widget(id: "count", text: "1")
    end

    test "/ui/hotkeys after keymap changes", %{conn: conn} do
      for message <- [
            {:remap, :save, "Ctrl+Shift+S"},
            {:disable_hotkey, :save},
            {:set_enabled, :save, false}
          ] do
        {:ok, view, _html} = live(conn, "/ui/hotkeys")
        send(view.pid, message)
        assert accessibility_problems(view) == [], inspect(message)
      end
    end

    test "a view check sees the keymap after a change made by the app", %{conn: conn} do
      # Proves the view path reads the current keymap, so the passing
      # checks above are not reading a stale one.
      {:ok, view, _html} = live(conn, "/ui/hotkeys")
      assert accessibility_problems(view) == []

      send(view.pid, {:remap, :save, "Escape"})

      assert [%{reason: :hotkey_conflict, message: message}] = accessibility_problems(view)
      assert message =~ ":web hotkey Escape of :save"
    end
  end

  describe "role and name (WCAG 1.3.1, 4.1.2, 2.5.3)" do
    test "a type without a definition gives :missing_role and does not crash" do
      state = %TestRenderer{
        tree: Widget.new("Column", [], [Widget.new("Text", [], ["Hi"])]),
        defs: [Widgets.Column]
      }

      assert [%{reason: :missing_role, path: [0], id: nil, type: "Text", wcag: wcag}] =
               accessibility_problems(state)

      assert "1.3.1" in wcag
      assert "4.1.2" in wcag
    end

    test "an event bound on a non-interactive role gives :missing_role" do
      stepper = Widget.new("Stepper", id: "s", events: [on_change: "step"])

      assert Enum.any?(
               accessibility_problems(state(stepper, [TestWidgets.Stepper])),
               &match?(%{reason: :missing_role, id: "s"}, &1)
             )
    end

    test "the TextInputAppLive view gives :missing_role for its Text bound to on_change", %{
      conn: conn
    } do
      {:ok, view, _html} = live_isolated(conn, TextInputAppLive, session: %{"disabled" => false})

      assert Enum.any?(
               accessibility_problems(view),
               &match?(%{reason: :missing_role, id: "name", type: "Text"}, &1)
             )
    end

    test "a blank or empty Button label gives :missing_name" do
      for label <- ["  ", ""] do
        state = state(Widget.new("Button", id: "b", label: label))

        assert [%{reason: :missing_name, id: "b", type: "Button", wcag: ["4.1.2"]}] =
                 accessibility_problems(state)
      end
    end

    test "adjacent text in a Text gives :adjacent_text" do
      state = state(Widget.new("Text", [id: "t"], ["Hello", "world"]))

      assert [%{reason: :adjacent_text, id: "t", wcag: ["1.3.1", "2.5.3"], message: message}] =
               accessibility_problems(state)

      assert message =~ ~s("Helloworld")
    end

    test "text separated by a widget, or adjacent text in a Column, passes" do
      separated = Widget.new("Text", [id: "t"], ["Hello", Widget.new("Text", [], ["x"]), "world"])
      assert accessibility_problems(state(separated)) == []

      assert accessibility_problems(state(column(["Hello", "world"]))) == []
    end

    test "a Text with no children gives no :missing_name" do
      assert accessibility_problems(state(Widget.new("Text", id: "t"))) == []
    end
  end

  describe "keyboard and focus (WCAG 2.1.1, 2.4.3, 2.5.1)" do
    defp divided_button(opts) do
      button = Widget.new("Button", [id: "b", label: "Go", events: [on_press: "go"]] ++ opts)
      state(Widget.new("Divider", [], [button]), TestWidgets.all())
    end

    test "an enabled control inside a decorative widget gives :unreachable" do
      state = divided_button([])

      assert [%{reason: :unreachable, id: "b", type: "Button", wcag: ["2.1.1", "2.4.3"]}] =
               accessibility_problems(state)

      assert TestRenderer.focus(state, "b") == {:error, :not_focusable}
    end

    test "a disabled control inside a decorative widget passes" do
      assert accessibility_problems(divided_button(disabled: true)) == []
    end

    test "an enabled control inside content hidden per instance (inert) is not :unreachable (R-033)" do
      button = Widget.new("Button", id: "b", label: "Go", events: [on_press: "go"])

      for props <- [[opacity: 0], [decorative: true]] do
        state = state(Widget.new("AnimatedOpacity", props, [column([button])]))
        assert accessibility_problems(state) == [], inspect(props)
        assert TestRenderer.focus(state, "b") == {:error, :not_focusable}
      end
    end

    test "a decorative widget inside content hidden per instance still makes its control :unreachable" do
      button = Widget.new("Button", id: "b", label: "Go", events: [on_press: "go"])
      divider = Widget.new("Divider", [], [button])

      state =
        state(
          Widget.new("AnimatedOpacity", [opacity: 0], [divider]),
          [Widgets.AnimatedOpacity, TestWidgets.Divider, TestWidgets.Button]
        )

      assert [%{reason: :unreachable, id: "b"}] = accessibility_problems(state)
    end

    test "an event no keyboard can trigger gives :pointer_only" do
      long_press = Widget.new("LongPress", id: "lp", label: "Hold", events: [on_long_press: "x"])

      assert [%{reason: :pointer_only, id: "lp", wcag: ["2.1.1", "2.5.1"], message: message}] =
               accessibility_problems(state(long_press, [TestWidgets.LongPress]))

      assert message =~ "on_long_press"
      assert message =~ ":button"

      press = Widget.new("LongPress", id: "lp", label: "Hold", events: [on_press: "x"])
      assert accessibility_problems(state(press, [TestWidgets.LongPress])) == []
    end

    test "Stepper with on_change gives :missing_role then :pointer_only" do
      stepper = Widget.new("Stepper", id: "s", events: [on_change: "step"])

      assert [%{reason: :missing_role, id: "s"}, %{reason: :pointer_only, id: "s"}] =
               accessibility_problems(state(stepper, [TestWidgets.Stepper]))
    end

    test "a decorative widget that binds an event is reported three ways" do
      state = %TestRenderer{
        tree: %Widget{type: "Divider", id: "d", events: %{on_press: "x"}},
        defs: [TestWidgets.Divider]
      }

      assert reasons(accessibility_problems(state)) == [
               :missing_role,
               :unreachable,
               :pointer_only
             ]
    end
  end

  describe "hotkeys (WCAG 2.1.4, 2.1.1)" do
    test "two actions on one hotkey give one :hotkey_conflict on a renderer state" do
      state = state(column([Widget.new("Text", [id: "title"], ["Document"])]))

      assert [%{reason: :hotkey_conflict, wcag: ["2.1.4", "2.1.1"], message: message}] =
               accessibility_problems(state, keymap: ConflictKeymapAppLive.conflicting_keymap())

      for part <- [":web", "Control+S", ":save", ":store"], do: assert(message =~ part)
    end

    test "the same conflict is found through the app's keymap/1", %{conn: conn} do
      {:ok, view, _html} = live_isolated(conn, ConflictKeymapAppLive)

      assert [%{reason: :hotkey_conflict, message: message}] = accessibility_problems(view)
      assert message =~ ":web hotkey Control+S is used by :save and :store"

      error = assert_raise ExUnit.AssertionError, fn -> assert_accessible(view) end
      assert error.message =~ "found 1 problem(s)"
    end

    test "two Buttons naming the same action give :hotkey_conflict naming both" do
      tree =
        column([
          Widget.new("Button", id: "a", label: "Save", action: "save"),
          Widget.new("Button", id: "b", label: "Save too", action: "save")
        ])

      assert [%{reason: :hotkey_conflict, message: message}] =
               accessibility_problems(state(tree), keymap: HotkeyAppLive.default_keymap())

      assert message =~ ~s(action "save")
      assert message =~ ~s("a")
      assert message =~ ~s("b")
    end

    test "a hotkey on a key controls need gives one problem per platform" do
      for key <- ["ArrowDown", "Escape", "Home", "Backspace", "Shift+Space"] do
        problems =
          accessibility_problems(state(Widget.new("Text", [], ["Hi"])),
            keymap: keymap(%{default: key})
          )

        assert reasons(problems) == List.duplicate(:hotkey_conflict, 6), key

        platforms =
          Enum.map(problems, fn %{message: message} ->
            [_, platform] = Regex.run(~r/keymap: :(\w+) hotkey/, message)
            String.to_existing_atom(platform)
          end)

        assert platforms == Action.platforms()
      end
    end

    test "a modified arrow key passes" do
      state = state(Widget.new("Text", [], ["Hi"]))
      assert accessibility_problems(state, keymap: keymap(%{default: "Ctrl+ArrowDown"})) == []
    end

    test "a text-editing hotkey fails only when a text field is in the tree" do
      field_tree = column([Widget.new("Field", id: "f", label: "Name")])
      field_state = state(field_tree, Widgets.core() ++ [TestWidgets.Field])
      core_state = state(column([Widget.new("Button", id: "ok", label: "OK")]))

      for {hotkeys, platform, aria} <- [
            {%{web: "Ctrl+A"}, ":web", "Control+A"},
            {%{macos: "Cmd+Z"}, ":macos", "Meta+Z"}
          ] do
        keymap = keymap(hotkeys)

        assert [%{reason: :hotkey_conflict, message: message}] =
                 accessibility_problems(field_state, keymap: keymap)

        assert message =~ "#{platform} hotkey #{aria}"
        assert accessibility_problems(core_state, keymap: keymap) == []
      end
    end

    test "turning the conflicting hotkey off with Keymap.disable/3 makes the target pass" do
      text_state = state(Widget.new("Text", [], ["Hi"]))

      {:ok, keymap} = Keymap.disable(ConflictKeymapAppLive.conflicting_keymap(), :store, :web)
      assert assert_accessible(text_state, keymap: keymap) === text_state

      {:ok, keymap} = Keymap.disable(keymap(%{default: "ArrowDown"}), :act, :all)
      assert assert_accessible(text_state, keymap: keymap) === text_state

      field_state = state(Widget.new("Field", id: "f", label: "Name"), [TestWidgets.Field])
      {:ok, keymap} = Keymap.disable(keymap(%{web: "Ctrl+A"}), :act, :web)
      assert assert_accessible(field_state, keymap: keymap) === field_state
    end

    test "without keymap: no :hotkey_conflict is reported" do
      tree =
        column([
          Widget.new("Button", id: "a", label: "Save", action: "save"),
          Widget.new("Button", id: "b", label: "Save too", action: "save")
        ])

      assert accessibility_problems(state(tree)) == []
    end
  end

  describe "scrolling lists (R-022)" do
    defp notes_list(props) do
      Widget.new(
        "ListView",
        [id: "notes"] ++ props,
        for({id, text} <- [a: "Milk", b: "Bread", c: "Eggs"]) do
          Widget.new("Text", [id: Atom.to_string(id)], [text])
        end
      )
    end

    defp in_scroll(list, label \\ "Notes"),
      do: Widget.new("ScrollView", [id: "scroll", label: label], [list])

    test "passes for a ScrollView holding a static ListView of three items with on_select" do
      tree = in_scroll(notes_list(label: "Notes", events: [on_select: "open"]))
      s = state(tree)

      assert assert_accessible(s) === s
      assert accessibility_problems(s) == []
    end

    test "the list and the scroll area expose role and name (1.3.1, 4.1.2)" do
      s = state(in_scroll(notes_list(label: "Groceries")))

      assert_widget(s, id: "notes", role: :list, name: "Groceries")
      assert_widget(s, id: "scroll", role: :group, name: "Notes")
    end

    test "reports :missing_name for a ListView with an empty label" do
      s = state(in_scroll(notes_list(label: "", events: [on_select: "open"])))

      assert [%{reason: :missing_name, id: "notes", type: "ListView", wcag: ["4.1.2"]} = problem] =
               accessibility_problems(s)

      assert problem.message =~ ":label"

      error = assert_raise ExUnit.AssertionError, fn -> assert_accessible(s) end
      assert error.message =~ "assert_accessible/1 found 1 problem(s)"
    end

    test "reports :missing_name for a ScrollView with a blank label" do
      s = state(in_scroll(notes_list(label: "Notes"), "  "))

      assert [%{reason: :missing_name, id: "scroll", type: "ScrollView"}] =
               accessibility_problems(s)
    end

    test "on_select on a :list is keyboard-operable and needs no interactive role (2.1.1)" do
      s = state(notes_list(label: "Notes", events: [on_select: "open"]))
      refute Enum.any?(accessibility_problems(s), &(&1.reason in [:missing_role, :pointer_only]))
    end

    test "on_select on another role is still :missing_role and :pointer_only" do
      defmodule SelectableText do
        @moduledoc false
        use LiveViewNative.UI.WidgetDef, type: "SelectableText"
        event(:on_select, value: :string)
        accessibility(role: :text)
      end

      tree = Widget.new("SelectableText", id: "t", events: [on_select: "pick"])
      s = state(tree, [SelectableText])

      assert reasons(accessibility_problems(s)) == [:missing_role, :pointer_only]
    end

    test "a :group without a declared name source is not asked for a name" do
      defmodule PlainGroup do
        @moduledoc false
        use LiveViewNative.UI.WidgetDef, type: "PlainGroup"
        accessibility(role: :group)
      end

      assert accessibility_problems(state(Widget.new("PlainGroup", []), [PlainGroup])) == []
    end

    test "a Button with action in a static ListView without on_select passes with a keymap" do
      {:ok, keymap} =
        Keymap.new([Action.new!(id: :save, label: "Save", hotkeys: %{web: "Ctrl+S"})])

      button =
        Widget.new("Button",
          id: "save",
          label: "Save",
          action: "save",
          events: [on_press: "save"]
        )

      tree =
        Widget.new("ListView", [id: "l", label: "Files"], [Widget.new("Row", [id: "r"], [button])])

      s = state(tree)

      assert assert_accessible(s, keymap: keymap) === s
    end
  end

  describe "grids (R-023)" do
    defp photo_grid(label) do
      button = Widget.new("Button", id: "share", label: "Share", events: [on_press: "share"])

      Widget.new("GridView", [id: "photos", label: label, max_item_extent: 200], [
        Widget.new("Text", [id: "a"], ["Beach"]),
        Widget.new("Column", [id: "b"], [Widget.new("Text", [], ["Hills"]), button]),
        Widget.new("Text", [id: "c"], ["City"])
      ])
    end

    test "passes for a grid of three keyed items, one holding a bound Button (2.1.1, 4.1.2)" do
      s = state(photo_grid("Photos"))

      assert assert_accessible(s) === s
      assert accessibility_problems(s) == []
      assert_widget(s, id: "photos", role: :list, name: "Photos")
      assert_widget(s, id: "share", role: :button, name: "Share")
    end

    test "reports :missing_name for a GridView with an empty label (4.1.2)" do
      s = state(photo_grid(""))

      assert [%{reason: :missing_name, id: "photos", type: "GridView", wcag: ["4.1.2"]}] =
               accessibility_problems(s)

      assert_raise ExUnit.AssertionError, fn -> assert_accessible(s) end
    end
  end

  # Text and media (docs/adr/R-024.md). `TestRenderer.render/2` checks only
  # props, not the HTML renderer's `:missing_alt` rule, so a tree with an
  # unnamed image can be built here.
  describe "text and media (R-024)" do
    test "no problem for a decorative Image or Icon without a name (1.1.1)" do
      s =
        state(
          column([
            Widget.new("Image", id: "bg", asset: "bg.png", decorative: true),
            Widget.new("Icon", id: "star", name: "star", decorative: true)
          ])
        )

      assert accessibility_problems(s) == []
      assert assert_accessible(s) === s
    end

    test ":missing_name for an Image or Icon without a name that is not decorative (4.1.2)" do
      s =
        state(
          column([
            Widget.new("Image", id: "logo", asset: "logo.png"),
            Widget.new("Icon", id: "close", name: "close", label: " ")
          ])
        )

      assert [
               %{reason: :missing_name, id: "logo", type: "Image"},
               %{reason: :missing_name, id: "close", type: "Icon"}
             ] = accessibility_problems(s)

      assert_raise ExUnit.AssertionError, fn -> assert_accessible(s) end
    end

    test "no problem for a named Image and Icon" do
      s =
        state(
          column([
            Widget.new("Image", id: "logo", asset: "logo.png", alt: "Logo"),
            Widget.new("Icon", id: "close", name: "close", label: "Close")
          ])
        )

      assert accessibility_problems(s) == []
    end

    test ":adjacent_text for a RichText with two text nodes next to each other (1.3.1)" do
      s = state(Widget.new("RichText", [id: "p"], ["Hello ", "world"]))

      assert [%{reason: :adjacent_text, id: "p", type: "RichText"}] = accessibility_problems(s)
    end

    test "no problem for a RichText of text and Spans; its name is all of its text" do
      tree =
        Widget.new("RichText", [id: "p"], [
          "Hello ",
          Widget.new("Span", [weight: :bold], ["bold"]),
          " world"
        ])

      s = state(tree)
      assert accessibility_problems(s) == []
      assert_widget(s, id: "p", role: :text, name: "Hello bold world")
    end

    test "styled Text keeps role :text and its name" do
      s = state(Widget.new("Text", [id: "h", style: :headline, weight: :bold], ["Title"]))
      assert accessibility_problems(s) == []
      assert_widget(s, id: "h", role: :text, name: "Title")
    end
  end
end
