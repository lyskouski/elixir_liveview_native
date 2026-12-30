defmodule LiveViewNative.UI.Widgets.GestureDetectorTest do
  # GestureDetector (docs/adr/R-034.md): definition, structure errors,
  # render errors, TestRenderer roles, names and states, exact HTML
  # (snapshots in test/fixtures/html_renderer/gestures/), the stylesheet,
  # contrast and the single code base.
  use ExUnit.Case, async: true
  use LiveViewNative.UI.Test

  import LiveViewNative.UI.Snapshot, only: [assert_snapshot: 2]

  alias LiveViewNative.UI.{
    Action,
    Contrast,
    Display,
    HTMLRenderer,
    Snapshot,
    Theme,
    TestRenderer,
    Widget,
    WidgetDef,
    Widgets
  }

  alias LiveViewNative.UI.Action.Keymap
  alias LiveViewNative.UI.Widgets.GestureDetector

  @gestures ~w(double_tap long_press swipe_left swipe_right swipe_up swipe_down)a
  @part_events ~w(on_double_tap on_long_press on_swipe_down on_swipe_left on_swipe_right on_swipe_up)a

  # Builders

  defp text(t \\ "Ada: see you at 5"), do: Widget.new("Text", [], [t])
  defp page(children), do: Widget.new("Column", [], children)

  defp detector(props, children \\ nil) do
    Widget.new(
      "GestureDetector",
      Keyword.merge([id: "row", label: "Message from Ada"], props),
      children || [text()]
    )
  end

  defp label_props do
    for g <- @gestures, do: {:"#{g}_label", "#{g} label"}
  end

  defp all_events do
    [on_tap: "open"] ++ for(g <- @gestures, do: {:"on_#{g}", "#{g}"})
  end

  defp full(props \\ []), do: detector(label_props() ++ [events: all_events()] ++ props)

  defp keymap do
    {:ok, keymap} =
      Keymap.new([
        Action.new!(id: :open, label: "Open", hotkeys: %{web: "Alt+O"}),
        Action.new!(id: :like, label: "Like", hotkeys: %{web: "Alt+L"}),
        Action.new!(id: :archive, label: "Archive", hotkeys: %{web: "Alt+A"})
      ])

    keymap
  end

  defp validate(tree), do: WidgetDef.validate_tree(tree, Widgets.core())

  defp errors(tree) do
    assert {:error, errors} = validate(tree)
    errors
  end

  defp reasons(tree), do: tree |> errors() |> Enum.map(&{&1.reason, &1.prop})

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

  defp doc(tree, opts \\ []), do: Floki.parse_fragment!(html!(tree, opts))

  defp attr(doc, selector, name) do
    case doc |> Floki.find(selector) |> Floki.attribute(name) do
      [value] -> value
      [] -> nil
    end
  end

  defp nodes(tree) do
    assert {:ok, state} = TestRenderer.render(tree, defs: Widgets.core())
    TestRenderer.accessibility(state)
  end

  defp info(tree, id), do: Enum.find(nodes(tree), &(&1.id == id and not Map.has_key?(&1, :part)))

  defp part(tree, id, event),
    do: Enum.find(nodes(tree), &(&1.id == id and Map.get(&1, :part) == event))

  defp moduledoc(module) do
    {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(module)
    doc
  end

  describe "definition" do
    test "Widgets.core/0 includes GestureDetector right after AnimatedSwitcher" do
      assert GestureDetector in Widgets.core()
      assert Enum.take(Widgets.core(), -2) == [Widgets.AnimatedSwitcher, GestureDetector]
      assert GestureDetector.__widget_def__().type == "GestureDetector"
    end

    test "props: label, disabled, action and a label, action and disabled prop per gesture" do
      props = GestureDetector.__widget_def__().props
      by_name = Map.new(props, &{&1.name, &1})

      assert %{type: :string, required: true} = by_name.label
      assert %{type: :boolean, default: false} = by_name.disabled
      assert %{type: :string, required: false} = by_name.action

      for g <- @gestures do
        assert %{type: :string, required: false} = by_name[:"#{g}_label"]
        assert %{type: :string, required: false} = by_name[:"#{g}_action"]
        assert %{type: :boolean, default: false} = by_name[:"#{g}_disabled"]
      end

      assert length(props) == 3 + 3 * 6
    end

    test "events: on_tap, and one part button event per other gesture, none with a value" do
      events = GestureDetector.__widget_def__().events
      assert events |> Map.keys() |> Enum.sort() == Enum.sort([:on_tap | @part_events])
      refute Map.has_key?(events.on_tap, :part)

      for g <- @gestures do
        spec = Map.fetch!(events, :"on_#{g}")
        assert spec.value == nil

        assert spec.part == %{
                 role: :button,
                 name: {:prop, :"#{g}_label"},
                 action: :"#{g}_action",
                 disabled: {:prop, :"#{g}_disabled"}
               }
      end
    end

    test "accessibility: a button named by label when on_tap is bound, else a group" do
      a = GestureDetector.__widget_def__().accessibility
      assert a.role == :button
      assert a.name == {:prop, :label}
      assert a.state == %{disabled: {:prop, :disabled}}
      assert a.role_if == {:bound, :on_tap}
      assert a.else_role == :group
    end

    test "Display.part_specs/1 lists the six parts in sorted order" do
      assert Display.part_specs(GestureDetector.__widget_def__().events) ==
               Enum.map(@part_events, fn event ->
                 g = event |> Atom.to_string() |> String.replace_prefix("on_", "")
                 {event, :"#{g}_action", :"#{g}_disabled"}
               end)
    end

    test "the moduledocs list it, point at the ADR and have an Accessibility section" do
      doc = moduledoc(GestureDetector)
      assert doc =~ "docs/adr/R-034.md"
      assert doc =~ "## Accessibility"

      widgets = moduledoc(Widgets)
      assert widgets =~ inspect(GestureDetector)
      assert widgets =~ "docs/adr/R-034.md"
      refute widgets =~ "R-034 remains"

      assert moduledoc(HTMLRenderer) =~ "| `GestureDetector` |"
    end
  end

  describe "WidgetDef extensions (D2, D3)" do
    test "else_role: :group compiles, and :button is still rejected" do
      [{module, _binary}] =
        Code.compile_string("""
        defmodule LiveViewNative.UI.GestureDetectorTest.GroupElse do
          use LiveViewNative.UI.WidgetDef, type: "GroupElse"
          prop :l, :string
          event :on_tap
          accessibility role: :button, name: {:prop, :l}, role_if: {:bound, :on_tap}, else_role: :group
        end
        """)

      definition = module.__widget_def__()
      assert WidgetDef.role(definition, Widget.new("GroupElse", l: "x")) == :group

      error =
        assert_raise ArgumentError, fn ->
          Code.compile_string("""
          defmodule LiveViewNative.UI.GestureDetectorTest.ButtonElse do
            use LiveViewNative.UI.WidgetDef, type: "ButtonElse"
            prop :l, :string
            event :on_tap
            accessibility role: :button, name: {:prop, :l}, role_if: {:bound, :on_tap}, else_role: :button
          end
          """)
        end

      assert Exception.message(error) =~ ":else_role must be one of [:text, :generic, :group]"
    end

    test "WidgetDef.interactive_roles/0 is the list of control roles" do
      assert WidgetDef.interactive_roles() ==
               [
                 :button,
                 :link,
                 :checkbox,
                 :radio,
                 :switch,
                 :slider,
                 :textbox,
                 :combobox,
                 :tab,
                 :menuitem
               ]
    end
  end

  describe "validation" do
    test "accepts a Text or a Container child with every gesture bound and labelled" do
      assert {:ok, _} = validate(page([full()]))

      container = Widget.new("Container", [padding: 8], [text()])
      assert {:ok, _} = validate(page([full() |> Map.put(:children, [container])]))

      # Without events nothing is required but the label.
      assert {:ok, _} = validate(page([detector([])]))
    end

    test ":invalid_child for zero children, two children, text and a control" do
      for children <- [
            [],
            [text(), text("Two")],
            ["plain text"],
            [Widget.new("Button", id: "b", label: "Go", events: [on_press: "go"])],
            [Widget.new("Button", label: "Go")],
            [Widget.new("Container", [], [Widget.new("Button", label: "Go")])],
            [Widget.new("Checkbox", id: "c", label: "On", checked: false)]
          ] do
        tree = page([detector([events: [on_tap: "open"]], children)])
        assert {:invalid_child, nil} in reasons(tree), inspect(children)
      end
    end

    test "a control deep in the subtree is named with its path" do
      deep =
        Widget.new("Container", [], [Widget.new("Row", [], [Widget.new("Button", label: "Go")])])

      tree = page([detector([], [deep])])
      assert [error] = Enum.filter(errors(tree), &(&1.reason == :invalid_child))
      assert error.field == :children
      assert error.message =~ "a Button"
      assert error.message =~ "[0, 0, 0]"
    end

    test "a non-interactive widget that binds an event is a control too" do
      chip = Widget.new("Chip", id: "c", label: "Tag", events: [on_press: "t"])
      tree = page([detector([], [chip])])
      assert {:invalid_child, nil} in reasons(tree)

      # A static chip is text and is allowed.
      assert {:ok, _} = validate(page([detector([], [Widget.new("Chip", label: "Tag")])]))
    end

    test "a bound gesture without its label is :missing_required_prop" do
      for g <- @gestures do
        label = :"#{g}_label"
        tree = page([detector(events: [{:"on_#{g}", "h"}])])
        assert [error] = errors(tree)
        assert {error.reason, error.prop} == {:missing_required_prop, label}
        assert error.message =~ "on_#{g}"
        assert error.message =~ "for example"
      end
    end

    test "a blank label or <g>_label is :blank_prop" do
      assert {:blank_prop, :label} in reasons(page([detector(label: "  ")]))

      for g <- @gestures do
        label = :"#{g}_label"
        tree = page([detector([{label, " "}, events: [{:"on_#{g}", "h"}]])])
        assert {:blank_prop, label} in reasons(tree)
      end
    end

    test "label is required" do
      tree = Widget.new("GestureDetector", [id: "row"], [text()])
      assert {:missing_required_prop, :label} in reasons(page([tree]))
    end

    test "<g>_disabled on an unbound gesture is :state_without_event" do
      tree = page([detector(swipe_up_disabled: true, events: [on_tap: "open"])])
      assert [%{reason: :state_without_event, prop: :swipe_up_disabled}] = errors(tree)
    end
  end

  describe "render errors" do
    test "a bound event without an id is :missing_id" do
      tree = Widget.new("GestureDetector", [label: "L", events: [on_tap: "open"]], [text()])
      assert [%{reason: :missing_id, field: :events}] = html_errors(page([tree]))

      # Without events no id is needed.
      assert html!(Widget.new("GestureDetector", [label: "L"], [text()])) =~
               "lvn-gesture-detector"
    end

    test ":unknown_action for action and for every <g>_action" do
      tree =
        full([action: "nope"] ++ for(g <- @gestures, do: {:"#{g}_action", "nope_#{g}"}))

      errors = html_errors(page([tree]), keymap: keymap())
      unknown = for %{reason: :unknown_action, prop: prop} <- errors, do: prop

      assert Enum.sort(unknown) ==
               Enum.sort([:action | for(g <- @gestures, do: :"#{g}_action")])

      # No keymap at all is the same error.
      assert [%{reason: :unknown_action, prop: :double_tap_action}] =
               html_errors(page([full(double_tap_action: "like")]))
    end

    test ":action_without_event for an action whose event is unbound" do
      tree = detector(action: "open", double_tap_action: "like", events: [])
      errors = html_errors(page([tree]), keymap: keymap())

      assert Enum.map(errors, &{&1.reason, &1.prop}) == [
               {:action_without_event, :action},
               {:action_without_event, :double_tap_action}
             ]

      assert hd(errors).message =~ ":on_tap"
    end

    test ":duplicate_action between two gestures and with another widget" do
      tree = full(double_tap_action: "like", swipe_left_action: "like")

      assert [%{reason: :duplicate_action, prop: :swipe_left_action, first_path: [0]}] =
               html_errors(page([tree]), keymap: keymap())

      button =
        Widget.new("Button", id: "b", label: "Open", action: "open", events: [on_press: "o"])

      assert [%{reason: :duplicate_action, prop: :action, first_path: [0]}] =
               html_errors(page([button, full(action: "open")]), keymap: keymap())
    end

    test "the Chip's delete_action errors are unchanged" do
      chip =
        Widget.new("Chip", id: "c", label: "Py", delete_label: "Remove", delete_action: "like")

      assert [%{reason: :action_without_on_delete, prop: :delete_action}] =
               html_errors(page([chip]), keymap: keymap())
    end
  end

  describe "accessibility (TestRenderer)" do
    test "with on_tap: a :button named by label with the disabled state" do
      assert %{role: :button, name: "Message from Ada", state: %{disabled: false}} =
               info(full(), "row")

      assert %{role: :button, state: %{disabled: true}} = info(full(disabled: true), "row")
    end

    test "without on_tap: a :group with the same name" do
      tree = detector(swipe_left_label: "Archive", events: [on_swipe_left: "a"])
      assert %{role: :group, name: "Message from Ada"} = info(tree, "row")
    end

    test "each bound non-tap gesture is a :button part named by its label, with its own state" do
      tree = full(swipe_left_disabled: true)

      for g <- @gestures do
        event = :"on_#{g}"

        assert %{
                 part: ^event,
                 type: "GestureDetector",
                 role: :button,
                 name: name,
                 state: %{disabled: disabled},
                 hidden: false
               } = part(tree, "row", event)

        assert name == "#{g} label"
        assert disabled == (g == :swipe_left)
      end

      refute part(full(), "row", :on_tap)

      # A disabled detector disables every part.
      for event <- @part_events do
        assert %{state: %{disabled: true}} = part(full(disabled: true), "row", event)
      end
    end

    test "assert_accessible/1 passes with all seven events and reports no :pointer_only" do
      {:ok, state} = TestRenderer.render(page([full()]), defs: Widgets.core())
      assert accessibility_problems(state) == []
      assert_accessible(state)
    end
  end

  describe "exact HTML (snapshots)" do
    test "tap, group, all gestures, disabled, part disabled and hotkeys" do
      assert_snapshot(html!(detector(events: [on_tap: "open"])), "gestures/gesture_detector_tap")

      assert_snapshot(
        html!(detector(swipe_left_label: "Archive message", events: [on_swipe_left: "archive"])),
        "gestures/gesture_detector_group"
      )

      assert_snapshot(html!(full()), "gestures/gesture_detector_all")
      assert_snapshot(html!(full(disabled: true)), "gestures/gesture_detector_disabled")

      assert_snapshot(
        html!(full(swipe_left_disabled: true)),
        "gestures/gesture_detector_part_disabled"
      )

      hotkeys = full(action: "open", double_tap_action: "like", swipe_left_action: "archive")

      assert_snapshot(
        html!(hotkeys, keymap: keymap()),
        "gestures/gesture_detector_hotkeys"
      )
    end

    test "the snapshots sit in their own folder; no existing one changed name" do
      files =
        Snapshot.dir()
        |> Path.join("gestures/*.html")
        |> Path.wildcard()
        |> Enum.map(&Path.basename(&1, ".html"))
        |> Enum.sort()

      assert files ==
               ~w(gesture_detector_all gesture_detector_disabled gesture_detector_group
                  gesture_detector_hotkeys gesture_detector_part_disabled gesture_detector_tap)

      refute Enum.any?(Snapshot.all(), fn {name, _} -> name =~ "gesture" end)
    end

    test "every button is type=button and every kbd is aria-hidden; no glyph is exposed" do
      for file <- Path.wildcard(Path.join(Snapshot.dir(), "gestures/*.html")) do
        doc = file |> File.read!() |> Floki.parse_fragment!()

        for button <- Floki.find(doc, "button") do
          assert Floki.attribute(button, "type") == ["button"], file
          assert [_name] = Floki.attribute(button, "aria-label"), file
        end

        for node <- Floki.find(doc, "kbd") ++ Floki.find(doc, "svg") do
          assert Floki.attribute(node, "aria-hidden") == ["true"], file
        end
      end
    end
  end

  describe "exact HTML (attributes)" do
    test "with on_tap the surface is role=button, a Tab stop, named and wired" do
      doc = doc(full())
      surface = ".lvn-gesture-detector__surface"
      assert attr(doc, surface, "role") == "button"
      assert attr(doc, surface, "tabindex") == "0"
      assert attr(doc, surface, "aria-label") == "Message from Ada"
      assert attr(doc, surface, "aria-disabled") == nil
      assert attr(doc, surface, "phx-click") == "open"
      assert attr(doc, surface, "phx-value-lvn_widget") == "row"
      assert attr(doc, surface, "phx-value-lvn_event") == "on_tap"

      assert attr(doc, "#row", "phx-hook") == "LvnGesture"

      assert attr(doc, "#row", "data-lvn-gestures") ==
               "on_tap on_double_tap on_long_press on_swipe_down on_swipe_left on_swipe_right on_swipe_up"

      assert attr(doc, "#row", "data-lvn-on-tap") == "open"
      assert attr(doc, "#row", "data-lvn-on-swipe-left") == "swipe_left"
    end

    test "without on_tap the surface is a named group and not a Tab stop" do
      doc = doc(detector(swipe_up_label: "Refresh", events: [on_swipe_up: "r"]))
      surface = ".lvn-gesture-detector__surface"
      assert attr(doc, surface, "role") == "group"
      assert attr(doc, surface, "aria-label") == "Message from Ada"
      assert attr(doc, surface, "tabindex") == nil
      assert attr(doc, surface, "phx-click") == nil
    end

    test "one native part button per bound non-tap gesture, after the surface, in sorted order" do
      doc = doc(full())
      buttons = Floki.find(doc, "button")

      assert Enum.map(buttons, &(&1 |> Floki.attribute("phx-value-lvn_event") |> hd())) ==
               Enum.map(@part_events, &Atom.to_string/1)

      for button <- buttons do
        [event] = Floki.attribute(button, "phx-value-lvn_event")
        g = String.replace_prefix(event, "on_", "")
        assert Floki.attribute(button, "aria-label") == ["#{g} label"]
        assert Floki.attribute(button, "data-lvn-gesture") == [event]
        assert Floki.attribute(button, "phx-click") == [g]
        assert Floki.text(button) == "#{g} label"
      end

      # The buttons are outside the surface, so no control is nested in it.
      assert Floki.find(doc, ".lvn-gesture-detector__surface button") == []
      assert Floki.find(doc(detector(events: [on_tap: "open"])), "button") == []

      assert Floki.find(doc(detector(events: [on_tap: "open"])), ".lvn-gesture-detector__actions") ==
               []
    end

    test "a disabled detector has no Tab stops, no wiring and disabled buttons" do
      html = html!(full(disabled: true))
      doc = Floki.parse_fragment!(html)
      surface = ".lvn-gesture-detector__surface"
      assert attr(doc, surface, "aria-disabled") == "true"
      assert attr(doc, surface, "tabindex") == nil
      refute html =~ "phx-click"
      assert attr(doc, "#row", "data-lvn-gestures") == ""
      assert attr(doc, "#row", "class") == "lvn-gesture-detector lvn-gesture-detector--disabled"

      for button <- Floki.find(doc, "button") do
        assert Floki.attribute(button, "disabled") != []
      end
    end

    test "a disabled gesture disables only its button and leaves the data attributes" do
      doc = doc(full(swipe_left_disabled: true))
      assert attr(doc, ~s(button[data-lvn-gesture="on_swipe_left"]), "disabled") != nil
      assert attr(doc, ~s(button[data-lvn-gesture="on_swipe_left"]), "phx-click") == nil
      assert attr(doc, ~s(button[data-lvn-gesture="on_swipe_right"]), "disabled") == nil
      refute attr(doc, "#row", "data-lvn-gestures") =~ "on_swipe_left"
      assert attr(doc, "#row", "data-lvn-on-swipe-left") == nil
    end

    test "hotkeys: aria-keyshortcuts and an aria-hidden kbd hint, remapped or turned off" do
      tree = full(action: "open", double_tap_action: "like")
      doc = doc(tree, keymap: keymap())
      assert attr(doc, ".lvn-gesture-detector__surface", "aria-keyshortcuts") == "Alt+O"
      assert attr(doc, ".lvn-gesture-detector__surface kbd", "aria-hidden") == "true"
      like = ~s(button[data-lvn-gesture="on_double_tap"])
      assert attr(doc, like, "aria-keyshortcuts") == "Alt+L"
      assert attr(doc, like <> " kbd", "aria-hidden") == "true"
      # The name stays the label, not the label plus the hint.
      assert attr(doc, like, "aria-label") == "double_tap label"

      {:ok, remapped} = Keymap.remap(keymap(), :like, :web, "Alt+K")
      assert attr(doc(tree, keymap: remapped), like, "aria-keyshortcuts") == "Alt+K"

      {:ok, off} = Keymap.disable(keymap(), :like, :web)
      assert attr(doc(tree, keymap: off), like, "aria-keyshortcuts") == nil
      assert Floki.find(doc(tree, keymap: off), like <> " kbd") == []
    end

    test "touch-action classes follow the bound and enabled swipes" do
      surface_class = fn tree ->
        tree |> doc() |> attr(".lvn-gesture-detector__surface", "class")
      end

      base = "lvn-gesture-detector__surface"
      bound = fn events -> detector(label_props() ++ [events: events]) end

      assert surface_class.(bound.(on_tap: "t")) == base
      assert surface_class.(bound.(on_swipe_left: "l")) == base <> " #{base}--pan-y"
      assert surface_class.(bound.(on_swipe_right: "r")) == base <> " #{base}--pan-y"
      assert surface_class.(bound.(on_swipe_up: "u")) == base <> " #{base}--pan-x"
      assert surface_class.(bound.(on_swipe_down: "d")) == base <> " #{base}--pan-x"

      assert surface_class.(bound.(on_swipe_left: "l", on_swipe_down: "d")) ==
               base <> " #{base}--pinch-zoom"

      assert surface_class.(bound.(on_double_tap: "d")) == base <> " #{base}--manipulation"
      assert surface_class.(bound.(on_long_press: "m")) == base <> " #{base}--long-press"

      # A disabled swipe gives the axis back to the page.
      disabled_left =
        detector(label_props() ++ [swipe_left_disabled: true, events: [on_swipe_left: "l"]])

      assert surface_class.(disabled_left) == base
    end

    test "Display.gesture_events/1 is the data-lvn-gestures order" do
      assert Display.gesture_events(full()) == [:on_tap | @part_events]
      assert Display.gesture_events(full(disabled: true)) == []
      assert Display.gesture_events(detector([])) == []
    end
  end

  describe "stylesheet and contrast (1.4.1, 1.4.3, 1.4.4, 1.4.10, 1.4.11, 2.4.7)" do
    test "the part button text, border and focus ring reach the minimums in both themes" do
      for variant <- [:light, :dark] do
        c = Theme.effective_colors(%Theme{}, variant)
        # The button is text on the background token (D8).
        assert Contrast.ratio(c.text, c.background) >= 4.5, "#{variant} text"
        assert Contrast.ratio(c.border, c.background) >= 3.0, "#{variant} border"
        assert Contrast.ratio(c.focus, c.background) >= 3.0, "#{variant} focus"
      end
    end
  end

  describe "single code base" do
    test "the widget module holds no platform, HTML or CSS outside its docs" do
      source = File.read!("lib/live_view_native/ui/widgets/gesture_detector.ex")
      code = Regex.replace(~r/@moduledoc """.*?"""/s, source, "")

      for word <- ["<div", "class=", "\"web\"", ":web", "ios", "android", "phx-"] do
        refute code =~ word, word
      end
    end
  end
end
