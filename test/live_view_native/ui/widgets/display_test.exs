defmodule LiveViewNative.UI.Widgets.DisplayTest do
  # Card, ListTile, Divider, Chip, Badge, Avatar, LinearProgress and
  # CircularProgress (docs/adr/R-032.md): definitions, structure errors,
  # render errors, TestRenderer roles, names, values, states and
  # descriptions, exact HTML (snapshots in
  # test/fixtures/html_renderer/display/), the fixture screen in a running
  # App, the stylesheet, contrast and the single code base.
  use ExUnit.Case, async: true
  use LiveViewNative.UI.Test

  import ExUnit.CaptureLog
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import LiveViewNative.UI.Snapshot, only: [assert_snapshot: 2]

  alias LiveViewNative.UI.{
    Action,
    Event,
    HTMLRenderer,
    Snapshot,
    Theme,
    TestRenderer,
    Widget,
    WidgetDef,
    Widgets
  }

  alias LiveViewNative.UI.Action.Keymap
  alias LiveViewNativeTest.UI.{DisplayAppLive, DisplayScreens}

  @endpoint LiveViewNativeTest.Endpoint

  @modules [
    Widgets.Card,
    Widgets.ListTile,
    Widgets.Divider,
    Widgets.Chip,
    Widgets.Badge,
    Widgets.Avatar,
    Widgets.LinearProgress,
    Widgets.CircularProgress
  ]

  @files ~w(card list_tile divider chip badge avatar linear_progress circular_progress)

  # Builders

  defp page(children), do: Widget.new("Column", [], children)
  defp text(t \\ "Body"), do: Widget.new("Text", [], [t])
  defp card(props \\ [], children \\ [text()]), do: Widget.new("Card", props, children)
  defp tile(props, children \\ []), do: Widget.new("ListTile", props, children)
  defp chip(props), do: Widget.new("Chip", Keyword.merge([label: "Python"], props))
  defp divider(props \\ []), do: Widget.new("Divider", props)
  defp avatar(props), do: Widget.new("Avatar", props)
  defp linear(props), do: Widget.new("LinearProgress", Keyword.merge([label: "Upload"], props))

  defp circular(props),
    do: Widget.new("CircularProgress", Keyword.merge([label: "Saving"], props))

  defp mail(id \\ "mail"),
    do: Widget.new("IconButton", id: id, icon: "mail", label: "Mail", events: [on_press: "mail"])

  defp badge(props, children \\ [mail()]) do
    Widget.new(
      "Badge",
      Keyword.merge([id: "mail-badge", label: "3 unread messages"], props),
      children
    )
  end

  defp list(props, children), do: Widget.new("ListView", props, children)

  defp keymap do
    {:ok, keymap} =
      Keymap.new([
        Action.new!(id: :open_wifi, label: "Wi-Fi", hotkeys: %{web: "Alt+W"}),
        Action.new!(id: :tag, label: "Tag", hotkeys: %{web: "Alt+T"}),
        Action.new!(id: :untag, label: "Untag", hotkeys: %{web: "Alt+U"})
      ])

    keymap
  end

  defp validate(tree), do: WidgetDef.validate_tree(tree, Widgets.core())

  defp errors(tree) do
    assert {:error, errors} = validate(tree)
    errors
  end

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

  defp test_state(tree, opts \\ []) do
    assert {:ok, state} = TestRenderer.render(tree, Keyword.put(opts, :defs, Widgets.core()))
    state
  end

  defp nodes(tree), do: TestRenderer.accessibility(test_state(tree))

  defp info(tree, id), do: Enum.find(nodes(tree), &(&1.id == id and not Map.has_key?(&1, :part)))

  defp part(tree, id, event),
    do: Enum.find(nodes(tree), &(&1.id == id and Map.get(&1, :part) == event))

  defp moduledoc(module) do
    {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(module)
    doc
  end

  describe "definitions" do
    test "Widgets.core/0 has Tooltip and the eight display widgets, in the ticket's order, before the R-033 animations" do
      assert Enum.take(Widgets.core(), -13) ==
               [Widgets.Tooltip | @modules] ++
                 [
                   Widgets.AnimatedContainer,
                   Widgets.AnimatedOpacity,
                   Widgets.AnimatedSwitcher,
                   Widgets.GestureDetector
                 ]
    end

    test "types, roles and conditional roles follow the ADR" do
      defs = Map.new(@modules, &{&1.__widget_def__().type, &1.__widget_def__()})

      roles = Map.new(defs, fn {type, d} -> {type, d.accessibility.role} end)

      assert roles == %{
               "Card" => :group,
               "ListTile" => :button,
               "Divider" => :separator,
               "Chip" => :button,
               "Badge" => :generic,
               "Avatar" => :image,
               "LinearProgress" => :progressbar,
               "CircularProgress" => :progressbar
             }

      assert defs["Card"].accessibility.role_if == {:present, :label}
      assert defs["Card"].accessibility.else_role == :generic
      assert defs["ListTile"].accessibility.role_if == {:bound, :on_press}
      assert defs["ListTile"].accessibility.else_role == :text
      assert defs["Chip"].accessibility.role_if == {:bound, :on_press}
      assert defs["Chip"].accessibility.else_role == :text
      assert defs["Divider"].accessibility.orientation == {:prop, :axis}

      assert Map.keys(defs["ListTile"].events) == [:on_press]
      assert Map.keys(defs["Chip"].events) |> Enum.sort() == [:on_delete, :on_press]

      assert defs["Chip"].events.on_delete.part == %{
               role: :button,
               name: {:prop, :delete_label},
               action: :delete_action,
               disabled: {:prop, :delete_disabled}
             }
    end

    test "Card, Divider, Badge, Avatar and both progress widgets have no action and no events" do
      for module <-
            [
              Widgets.Card,
              Widgets.Divider,
              Widgets.Badge,
              Widgets.Avatar,
              Widgets.LinearProgress,
              Widgets.CircularProgress
            ] do
        definition = module.__widget_def__()

        refute Enum.any?(definition.props, &(&1.name in [:action, :delete_action])),
               inspect(module)

        assert definition.events == %{}, inspect(module)
      end
    end

    test "ListTile and Chip take actions; HTMLRenderer lists them as action types" do
      assert "ListTile" in HTMLRenderer.__action_types__()
      assert "Chip" in HTMLRenderer.__action_types__()
    end

    test "each moduledoc has Accessibility and points at the ADR; Widgets lists them" do
      for module <- @modules ++ [LiveViewNative.UI.Display] do
        assert moduledoc(module) =~ "docs/adr/R-032.md", inspect(module)
      end

      for module <- @modules, do: assert(moduledoc(module) =~ "## Accessibility", inspect(module))

      doc = moduledoc(Widgets)
      for module <- @modules, do: assert(doc =~ inspect(module))
      assert doc =~ "docs/adr/R-032.md"
      # R-034 added the GestureDetector, the last widget item.
      assert doc =~ "all widget items through R-034 are in place"
      refute doc =~ "R-032 to R-034"
    end

    test "single code base: no platform term, phx- or <div outside @moduledoc" do
      sources =
        Enum.map(@files, &"lib/live_view_native/ui/widgets/#{&1}.ex") ++
          ["test/support/ui_display_screens.ex"]

      for file <- sources do
        code = file |> File.read!() |> String.replace(~r/@moduledoc """.*?"""/s, "")
        refute code =~ ~r/:web|:ios|:android|:desktop|phx-|<div/, file
      end
    end
  end

  describe "structure errors (validate_tree/2)" do
    test "trees without the new widgets validate exactly as before" do
      old_core = Widgets.core() -- @modules

      for tree <- LiveViewNative.UI.WidgetTreeGen.core_trees(32, 200) do
        assert validate(tree) == WidgetDef.validate_tree(tree, old_core)
      end
    end

    test "the fixture screen is valid in every state" do
      base = Map.new(DisplayScreens.initial())

      for assigns <- [
            base,
            %{base | count: 0},
            %{base | count: 250},
            %{base | upload: nil},
            %{base | chip_disabled: true, py_selected: true, bt_selected: false}
          ] do
        assert {:ok, _} = validate(DisplayScreens.tree(assigns))
      end
    end

    test "a blank title, label, delete_label or initials is :blank_prop on that prop" do
      cases = [
        {tile(title: " "), :title},
        {card(label: " "), :label},
        {chip(label: " "), :label},
        {chip(id: "c", delete_label: " ", events: [on_delete: "rm"]), :delete_label},
        {badge(label: ""), :label},
        {avatar(label: " ", initials: "AL"), :label},
        {avatar(label: "Ada", initials: " "), :initials},
        {linear(label: " "), :label},
        {circular(label: ""), :label}
      ]

      for {widget, prop} <- cases do
        assert [%{reason: :blank_prop, path: [0], field: :props, prop: ^prop}] =
                 errors(page([widget])),
               "#{widget.type} #{prop}"
      end
    end

    test "an Avatar that is neither named nor decorative is :missing_alt" do
      assert [%{reason: :missing_alt, path: [0], prop: :label}] =
               errors(page([avatar(initials: "AL")]))

      assert {:ok, _} = validate(page([avatar(initials: "AL", decorative: true)]))
    end

    test "a decorative Avatar with a label is :conflicting_alt" do
      assert [%{reason: :conflicting_alt, path: [0], prop: :label}] =
               errors(page([avatar(label: "Ada", decorative: true)]))
    end

    test "an Avatar with a javascript:, data: or file: source is :invalid_image_source" do
      for props <- [
            [url: "javascript:alert(1)"],
            [url: "data:image/png;base64,AAAA"],
            [url: "file:///etc/passwd"],
            [asset: "file:///etc/passwd"],
            [asset: "../secret.png"],
            [asset: "a.png", url: "https://example.com/a.png"]
          ] do
        assert [%{reason: :invalid_image_source, path: [0]} = error] =
                 errors(page([avatar([label: "Ada"] ++ props)]))

        source = props |> Keyword.values() |> List.first()
        refute error.message =~ source
      end

      assert {:ok, _} = validate(page([avatar(label: "Ada", url: "https://example.com/a.png")]))
      assert {:ok, _} = validate(page([avatar(label: "Ada", asset: "images/ada.png")]))
    end

    test "Avatar initials longer than 3 characters are :invalid_prop_value" do
      assert [%{reason: :invalid_prop_value, prop: :initials}] =
               errors(page([avatar(label: "Ada", initials: "ABCD")]))
    end

    test "a Badge with zero, two, a text or a hidden child is :invalid_child" do
      for children <- [[], [mail("a"), mail("b")], ["3"], [divider(decorative: true)]] do
        assert [%{reason: :invalid_child, path: [0], field: :children}] =
                 errors(page([badge([], children)])),
               inspect(children)
      end
    end

    test "a Badge child where screen readers read no description is :invalid_child" do
      # Static text, a static tile or chip and a Card drop aria-describedby,
      # so the count would never be heard.
      for child <- [
            text(),
            tile(title: "Inbox"),
            chip(id: "c"),
            chip(id: "c", delete_label: "Remove Python", events: [on_delete: "d"]),
            card()
          ] do
        assert [%{reason: :invalid_child, path: [0], field: :children}] =
                 errors(page([badge([], [child])])),
               inspect(child)
      end

      for child <- [
            mail(),
            tile(id: "t", title: "Inbox", events: [on_press: "open"]),
            chip(id: "c", events: [on_press: "tag"]),
            avatar(label: "Ada", initials: "AL"),
            Widget.new("Tooltip", [id: "tip", message: "Opens your inbox"], [mail()])
          ] do
        assert {:ok, _} = validate(page([badge([], [child])])), inspect(child)
      end
    end

    test "a negative Badge count or a max below 1 is :out_of_range" do
      assert [%{reason: :out_of_range, prop: :count}] = errors(page([badge(count: -1)]))
      assert [%{reason: :out_of_range, prop: :max}] = errors(page([badge(max: 0)]))
    end

    test "a progress value outside min..max is :out_of_range, min >= max is :invalid_range" do
      for build <- [&linear/1, &circular/1] do
        assert [%{reason: :out_of_range, path: [0], prop: :value}] =
                 errors(page([build.(value: 101)]))

        assert [%{reason: :out_of_range, prop: :value}] =
                 errors(page([build.(value: 1, min: 2, max: 5)]))

        assert [%{reason: :invalid_range, path: [0], prop: :min}] =
                 errors(page([build.(min: 5, max: 5)]))

        assert [%{reason: :invalid_range, prop: :min}] =
                 errors(page([build.(value: 50, min: 10, max: 0)]))

        assert {:ok, _} = validate(page([build.(value: 0), build.(value: 100), build.([])]))
      end
    end

    test "Divider, Avatar, Chip and both progress widgets have no children" do
      for widget <- [
            divider(),
            avatar(label: "Ada"),
            chip([]),
            linear([]),
            circular([])
          ] do
        assert [%{reason: :children_not_allowed, path: [0], field: :children}] =
                 errors(page([%{widget | children: [text()]}])),
               widget.type
      end
    end

    test "a Chip that binds on_delete without delete_label is :missing_required_prop" do
      assert [%{reason: :missing_required_prop, path: [0], prop: :delete_label}] =
               errors(page([chip(id: "py", events: [on_delete: "rm"])]))
    end

    test "selected or disabled on a Chip without a button is :state_without_event" do
      assert [%{reason: :state_without_event, prop: :selected}] =
               errors(page([chip(selected: false)]))

      assert [%{reason: :state_without_event, prop: :disabled}] =
               errors(page([chip(disabled: true)]))

      assert {:ok, _} =
               validate(
                 page([
                   chip(
                     id: "py",
                     disabled: true,
                     delete_label: "Remove Python",
                     events: [on_delete: "rm"]
                   )
                 ])
               )
    end

    test "a ListTile with an Avatar child and leading_icon is :duplicate_slot" do
      tree =
        page([
          tile([title: "Ada", leading_icon: "person"], [avatar(initials: "AL", decorative: true)])
        ])

      assert [%{reason: :duplicate_slot, path: [0], prop: :leading_icon}] = errors(tree)
    end

    test "a ListTile allows only one decorative Avatar child (:invalid_child)" do
      for children <- [
            [avatar(label: "Ada", initials: "AL")],
            [text()],
            ["Ada"],
            [avatar(initials: "A", decorative: true), avatar(initials: "B", decorative: true)]
          ] do
        assert [%{reason: :invalid_child, path: [0], field: :children}] =
                 errors(page([tile([title: "Ada"], children)])),
               inspect(children)
      end

      assert {:ok, _} =
               validate(page([tile([title: "Ada"], [avatar(initials: "AL", decorative: true)])]))
    end

    test "selected or disabled on a ListTile without on_press is :state_without_event" do
      assert [%{reason: :state_without_event, prop: :selected}] =
               errors(page([tile(title: "Wi-Fi", selected: true)]))

      assert [%{reason: :state_without_event, prop: :disabled}] =
               errors(page([tile(title: "Wi-Fi", disabled: true)]))
    end
  end

  describe "render errors" do
    test "a pressable ListTile or Chip in a ListView with on_select is :nested_interactive" do
      for widget <- [
            tile(id: "t", title: "Wi-Fi", events: [on_press: "x"]),
            chip(id: "c", events: [on_press: "x"]),
            chip(id: "c", delete_label: "Remove Python", events: [on_delete: "x"])
          ] do
        tree = list([id: "l", label: "L", events: [on_select: "open"]], [widget])
        errors = html_errors(tree)

        assert Enum.any?(errors, &(&1.reason == :nested_interactive and &1.path == [0])),
               widget.type
      end

      # A static tile or chip is no control, so it is allowed.
      tree =
        list([id: "l", label: "L", events: [on_select: "open"]], [
          tile(id: "t", title: "Wi-Fi"),
          chip(id: "c")
        ])

      assert {:ok, _} = HTMLRenderer.render(tree, [])
    end

    test ":unknown_action for ListTile.action, Chip.action and Chip.delete_action" do
      tree =
        page([
          tile(id: "t", title: "Wi-Fi", action: "nope", events: [on_press: "x"]),
          chip(id: "c", action: "nope2", events: [on_press: "x"]),
          chip(
            id: "d",
            label: "Elixir",
            delete_label: "Remove Elixir",
            delete_action: "nope3",
            events: [on_delete: "x"]
          )
        ])

      unknown =
        tree
        |> html_errors(keymap: keymap())
        |> Enum.filter(&(&1.reason == :unknown_action))
        |> Enum.map(&{&1.path, &1.prop})
        |> Enum.sort()

      assert unknown == [{[0], :action}, {[1], :action}, {[2], :delete_action}]
    end

    test ":duplicate_action across tiles and chips, and for action == delete_action" do
      tree =
        page([
          tile(id: "t", title: "Wi-Fi", action: "tag", events: [on_press: "x"]),
          chip(id: "c", action: "tag", events: [on_press: "x"])
        ])

      assert [%{reason: :duplicate_action, path: [1], prop: :action, first_path: [0]}] =
               html_errors(tree, keymap: keymap())

      same =
        page([
          chip(
            id: "c",
            action: "tag",
            delete_label: "Remove Python",
            delete_action: "tag",
            events: [on_press: "x", on_delete: "y"]
          )
        ])

      assert [%{reason: :duplicate_action, path: [0], prop: :delete_action, first_path: [0]}] =
               html_errors(same, keymap: keymap())
    end

    test ":action_without_on_press and :action_without_on_delete" do
      assert [%{reason: :action_without_on_press, path: [0], prop: :action}] =
               html_errors(page([tile(id: "t", title: "Wi-Fi", action: "tag")]), keymap: keymap())

      assert [%{reason: :action_without_on_press, path: [0], prop: :action}] =
               html_errors(page([chip(id: "c", action: "tag")]), keymap: keymap())

      tree = page([chip(id: "c", delete_label: "Remove Python", delete_action: "untag")])

      assert [%{reason: :action_without_on_delete, path: [0], prop: :delete_action}] =
               html_errors(tree, keymap: keymap())
    end

    test "a Badge without an id is :missing_id" do
      tree = page([Widget.new("Badge", [label: "3 unread messages", count: 3], [mail()])])
      assert [%{reason: :missing_id, path: [0], field: :id}] = html_errors(tree)
    end
  end

  describe "TestRenderer roles, names, values, states and descriptions (1.1.1, 1.3.1, 4.1.2)" do
    test "a labelled Card is a :group; an unlabelled one is :generic and its children stay" do
      assert %{role: :group, name: "Account", state: %{}} =
               info(card(id: "c", label: "Account"), "c")

      assert %{role: :generic, name: nil, state: %{}} = info(card(id: "c"), "c")

      tree = card([id: "c"], [Widget.new("Text", [id: "t"], ["Body"])])
      assert %{role: :text, name: "Body", hidden: false} = info(tree, "t")
    end

    test "a pressable ListTile is a :button named by title, described by subtitle, with states" do
      tree = tile(id: "bt", title: "Bluetooth", subtitle: "On", events: [on_press: "x"])

      assert %{
               role: :button,
               name: "Bluetooth",
               description: "On",
               state: %{disabled: false, pressed: false}
             } = info(tree, "bt")

      assert %{state: %{pressed: true}} =
               info(%{tree | props: Map.put(tree.props, :selected, true)}, "bt")

      assert %{state: %{disabled: true}} =
               info(%{tree | props: Map.put(tree.props, :disabled, true)}, "bt")
    end

    test "a static ListTile is text in reading order, with no button and no state" do
      tree =
        tile(id: "wifi", title: "Wi-Fi", subtitle: "Connected", trailing_text: "2 networks")

      assert %{role: :text, name: "Wi-Fi", description: "Connected 2 networks", state: %{}} =
               info(tree, "wifi")

      refute Enum.any?(nodes(tree), &(&1.role == :button))
    end

    test "a ListTile's decorative Avatar is hidden" do
      tree = tile([id: "ada", title: "Ada"], [avatar(id: "av", initials: "AL", decorative: true)])
      assert %{hidden: true, role: nil} = info(tree, "av")
    end

    test "a Divider is a :separator with its orientation; a decorative one is hidden" do
      assert %{role: :separator, orientation: :horizontal, hidden: false} =
               info(divider(id: "d"), "d")

      assert %{role: :separator, orientation: :vertical} =
               info(divider(id: "d", axis: :vertical), "d")

      assert %{hidden: true, role: nil} = info(divider(id: "d", decorative: true), "d")
    end

    test "a static Chip is text; a pressable one a :button; a toggle has pressed" do
      assert %{role: :text, name: "Python", state: %{}} = info(chip(id: "c"), "c")

      pressable = info(chip(id: "c", events: [on_press: "x"]), "c")
      assert %{role: :button, name: "Python", state: %{disabled: false}} = pressable
      assert pressable.state[:pressed] == nil

      for selected <- [false, true] do
        assert %{role: :button, state: %{pressed: ^selected}} =
                 info(chip(id: "c", selected: selected, events: [on_press: "x"]), "c")
      end
    end

    test "the remove button is a separate :button part named by delete_label" do
      tree =
        chip(
          id: "ex",
          label: "Elixir",
          delete_label: "Remove Elixir",
          events: [on_press: "x", on_delete: "rm"]
        )

      assert %{role: :button, name: "Elixir"} = info(tree, "ex")

      assert %{
               part: :on_delete,
               type: "Chip",
               role: :button,
               name: "Remove Elixir",
               state: %{disabled: false},
               hidden: false
             } = part(tree, "ex", :on_delete)

      # A chip without on_delete has no part node.
      refute part(chip(id: "c", events: [on_press: "x"]), "c", :on_delete)
    end

    test "a disabled chip has disabled on both buttons; delete_disabled only on the part" do
      tree =
        chip(
          id: "ex",
          disabled: true,
          delete_label: "Remove Python",
          events: [on_press: "x", on_delete: "rm"]
        )

      assert %{state: %{disabled: true}} = info(tree, "ex")
      assert %{state: %{disabled: true}} = part(tree, "ex", :on_delete)

      tree = %{
        tree
        | props: tree.props |> Map.put(:disabled, false) |> Map.put(:delete_disabled, true)
      }

      assert %{state: %{disabled: false}} = info(tree, "ex")
      assert %{state: %{disabled: true}} = part(tree, "ex", :on_delete)
    end

    test "a static chip with a remove button is text plus the part button" do
      tree = chip(id: "ex", delete_label: "Remove Python", events: [on_delete: "rm"])
      assert %{role: :text, state: %{}} = info(tree, "ex")
      assert %{role: :button, name: "Remove Python"} = part(tree, "ex", :on_delete)
    end

    test "a Badge adds its label to its child's description; a hidden badge adds nothing" do
      assert %{name: "Mail", description: "3 unread messages"} = info(badge(count: 3), "mail")
      assert %{description: "3 unread messages"} = info(badge(count: 300), "mail")
      assert %{description: "3 unread messages"} = info(badge([]), "mail")
      assert %{description: nil} = info(badge(count: 0), "mail")
      assert %{description: "3 unread messages"} = info(badge(count: 0, show_zero: true), "mail")
      assert %{role: :generic} = info(badge(count: 3), "mail-badge")
    end

    test "badge then tooltip: the description lists the badge label first" do
      tooltip =
        Widget.new("Tooltip", [id: "tip", message: "Opens your inbox"], [mail()])

      tree = badge([count: 3], [tooltip])
      assert %{description: "3 unread messages Opens your inbox"} = info(tree, "mail")
    end

    test "an Avatar is an :image named by label; a decorative one is hidden" do
      assert %{role: :image, name: "Ada Lovelace"} =
               info(avatar(id: "a", label: "Ada Lovelace", url: "https://example.com/a.png"), "a")

      assert %{role: :image, name: "Grace Hopper"} =
               info(avatar(id: "a", label: "Grace Hopper", initials: "GH"), "a")

      assert %{hidden: true, role: nil, name: nil} =
               info(avatar(id: "a", decorative: true), "a")
    end

    test "a progress widget is a :progressbar named by label, with a value or busy" do
      for build <- [&linear/1, &circular/1] do
        assert %{role: :progressbar, name: "Upload", value: 40, state: %{busy: false}} =
                 info(build.(id: "p", label: "Upload", value: 40), "p")

        assert %{role: :progressbar, value: nil, state: %{busy: true}} =
                 info(build.(id: "p"), "p")
      end
    end

    test "assert_widget/2 reads the conditional roles and the part-free node" do
      tree =
        page([
          chip(
            id: "ex",
            delete_label: "Remove Python",
            selected: true,
            events: [on_press: "x", on_delete: "y"]
          ),
          card(id: "c")
        ])

      state = test_state(tree)
      assert_widget(state, id: "ex", role: :button, name: "Python", state: [pressed: true])
      assert_widget(state, id: "c", role: :generic)
    end
  end

  describe "exact HTML (snapshots)" do
    test "Card" do
      assert_snapshot(html!(card()), "display/card_plain")
      assert_snapshot(html!(card(label: "Account", elevation: 2)), "display/card_labelled")
    end

    test "ListTile" do
      assert_snapshot(
        html!(
          tile(
            title: "Wi-Fi",
            subtitle: "Connected",
            leading_icon: "settings",
            trailing_text: "2 networks"
          )
        ),
        "display/list_tile_static"
      )

      pressable = [
        id: "bt",
        title: "Bluetooth",
        subtitle: "On",
        trailing_icon: "chevron_right",
        events: [on_press: "toggle_bt"]
      ]

      assert_snapshot(html!(tile(pressable)), "display/list_tile_pressable_subtitle")
      assert_snapshot(html!(tile(pressable ++ [selected: true])), "display/list_tile_selected")
      assert_snapshot(html!(tile(pressable ++ [disabled: true])), "display/list_tile_disabled")

      hotkey = tile(id: "wifi", title: "Wi-Fi", action: "open_wifi", events: [on_press: "wifi"])
      assert_snapshot(html!(hotkey, keymap: keymap()), "display/list_tile_hotkey")
    end

    test "Divider" do
      assert_snapshot(html!(divider()), "display/divider_horizontal")
      assert_snapshot(html!(divider(axis: :vertical, inset: :both)), "display/divider_vertical")
      assert_snapshot(html!(divider(decorative: true)), "display/divider_decorative")
    end

    test "Chip" do
      assert_snapshot(html!(chip(label: "Beta")), "display/chip_static")
      assert_snapshot(html!(chip(id: "py", events: [on_press: "tag"])), "display/chip_pressable")

      assert_snapshot(
        html!(chip(id: "py", selected: false, events: [on_press: "tag"])),
        "display/chip_toggle_off"
      )

      assert_snapshot(
        html!(chip(id: "py", selected: true, events: [on_press: "tag"])),
        "display/chip_toggle_on"
      )

      delete =
        chip(
          id: "ex",
          label: "Elixir",
          icon: "star",
          delete_label: "Remove Elixir",
          delete_action: "untag",
          events: [on_delete: "untag"]
        )

      assert_snapshot(html!(delete, keymap: keymap()), "display/chip_delete")

      disabled =
        chip(
          id: "py",
          selected: true,
          disabled: true,
          delete_label: "Remove Python",
          events: [on_press: "tag", on_delete: "untag"]
        )

      assert_snapshot(html!(disabled), "display/chip_disabled")
    end

    test "Badge" do
      assert_snapshot(html!(badge(count: 3)), "display/badge_count")
      assert_snapshot(html!(badge(count: 120)), "display/badge_over_max")
      assert_snapshot(html!(badge(label: "New messages")), "display/badge_dot")
      assert_snapshot(html!(badge(count: 0)), "display/badge_zero_hidden")
    end

    test "Avatar" do
      assert_snapshot(
        html!(avatar(label: "Ada Lovelace", url: "https://example.com/ada.png")),
        "display/avatar_picture"
      )

      assert_snapshot(
        html!(avatar(label: "Grace Hopper", initials: "GH", size: :large)),
        "display/avatar_initials"
      )

      assert_snapshot(html!(avatar(decorative: true)), "display/avatar_decorative")
    end

    test "LinearProgress and CircularProgress" do
      assert_snapshot(
        html!(linear(id: "upload", value: 40, value_text: "40 %")),
        "display/linear_progress_determinate"
      )

      assert_snapshot(html!(linear(id: "upload")), "display/linear_progress_indeterminate")

      assert_snapshot(
        html!(circular(id: "spin", value: 1, min: 0, max: 3, size: :small)),
        "display/circular_progress_determinate"
      )

      assert_snapshot(
        html!(circular(id: "spin", show_label: false)),
        "display/circular_progress_indeterminate"
      )
    end

    test "the snapshots are exactly the ADR's 27, apart from the top-level ones" do
      files =
        Snapshot.dir()
        |> Path.join("display/*.html")
        |> Path.wildcard()
        |> Enum.map(&Path.basename(&1, ".html"))
        |> Enum.sort()

      assert files == ~w(
               avatar_decorative avatar_initials avatar_picture badge_count badge_dot
               badge_over_max badge_zero_hidden card_labelled card_plain chip_delete
               chip_disabled chip_pressable chip_static chip_toggle_off chip_toggle_on
               circular_progress_determinate circular_progress_indeterminate divider_decorative
               divider_horizontal divider_vertical linear_progress_determinate
               linear_progress_indeterminate list_tile_disabled list_tile_hotkey
               list_tile_pressable_subtitle list_tile_selected list_tile_static
             )

      names = Enum.map(Snapshot.all(), &elem(&1, 0))
      refute Enum.any?(names, &(&1 =~ ~r/card|list_tile|divider|chip|badge|avatar|progress/))
    end

    test "no tabindex; every button is type=button; every svg and kbd is aria-hidden" do
      for file <- Path.wildcard(Path.join(Snapshot.dir(), "display/*.html")) do
        html = File.read!(file)
        doc = Floki.parse_fragment!(html)
        refute html =~ "tabindex", file
        refute html =~ "autofocus", file

        for button <- Floki.find(doc, "button") do
          assert Floki.attribute(button, "type") == ["button"], file
        end

        for node <- Floki.find(doc, "svg") ++ Floki.find(doc, "kbd") do
          assert Floki.attribute(node, "aria-hidden") == ["true"], file
        end
      end
    end
  end

  describe "exact HTML (attributes)" do
    defp doc(tree, opts \\ []), do: Floki.parse_fragment!(html!(tree, opts))

    defp attr(doc, selector, name) do
      case doc |> Floki.find(selector) |> Floki.attribute(name) do
        [value] -> value
        [] -> nil
      end
    end

    # Audit R-035 (4.1.3): a progress widget is a polite live region in
    # every state, and it never takes focus.
    test "LinearProgress and CircularProgress are polite live regions in every state" do
      for build <- [&linear/1, &circular/1],
          props <- [[value: 0], [value: 40, value_text: "40 %"], [value: 100], []] do
        doc = doc(build.([id: "p"] ++ props))
        assert attr(doc, "#p", "aria-live") == "polite"
        assert Floki.find(doc, "[autofocus], [tabindex]") == []
      end
    end

    test "Card: role and aria-label only when labelled" do
      assert attr(doc(card(label: "Account")), ".lvn-card", "role") == "group"
      assert attr(doc(card(label: "Account")), ".lvn-card", "aria-label") == "Account"
      assert attr(doc(card()), ".lvn-card", "role") == nil
    end

    test "ListTile: a native button, labelled by the title and described by the subtitle" do
      tree =
        tile(
          id: "bt",
          title: "Bluetooth",
          subtitle: "On",
          selected: true,
          events: [on_press: "x"]
        )

      doc = doc(tree)
      assert attr(doc, "button#bt", "type") == "button"
      assert attr(doc, "button#bt", "aria-labelledby") == "bt-title"
      assert attr(doc, "button#bt", "aria-describedby") == "bt-subtitle"
      assert attr(doc, "button#bt", "aria-pressed") == "true"

      disabled = doc(%{tree | props: Map.put(tree.props, :disabled, true)})
      assert attr(disabled, "button#bt", "disabled") != nil
      assert attr(disabled, "button#bt", "phx-click") == nil

      assert Floki.find(doc(tile(title: "Wi-Fi")), "button") == []
    end

    test "Divider: <hr>, aria-orientation for vertical, aria-hidden when decorative" do
      assert [{"hr", _, _}] = doc(divider())
      assert attr(doc(divider()), "hr", "aria-orientation") == nil
      assert attr(doc(divider(axis: :vertical)), "hr", "aria-orientation") == "vertical"
      assert attr(doc(divider(decorative: true)), "hr", "aria-hidden") == "true"
    end

    test "Chip: aria-pressed only for a toggle, the remove button has its name" do
      assert attr(doc(chip(id: "c", events: [on_press: "x"])), "button", "aria-pressed") == nil

      assert attr(
               doc(chip(id: "c", selected: false, events: [on_press: "x"])),
               "button",
               "aria-pressed"
             ) ==
               "false"

      tree = chip(id: "c", delete_label: "Remove Python", events: [on_delete: "x"])
      assert attr(doc(tree), "button.lvn-chip__delete", "aria-label") == "Remove Python"
      assert attr(doc(tree), "button.lvn-chip__delete", "phx-value-lvn_event") == "on_delete"
    end

    test "a pressable Chip as a list item: the id is on the <li> only, never twice" do
      pressable = chip(id: "py", events: [on_press: "tag"])

      for list <- [
            list([id: "tags", label: "Tags"], [pressable]),
            Widget.new("GridView", [id: "tags", label: "Tags", columns: 2], [pressable])
          ] do
        doc = doc(list)
        assert length(Floki.find(doc, "#py")) == 1
        assert [{"li", _, _}] = Floki.find(doc, "#py")
        assert attr(doc, "button.lvn-chip__main", "phx-value-lvn_widget") == "py"
      end
    end

    test "Badge: the count is aria-hidden and the child is described by the hidden label" do
      doc = doc(badge(count: 3))
      assert attr(doc, ".lvn-badge__count", "aria-hidden") == "true"
      assert doc |> Floki.find(".lvn-badge__count") |> Floki.text() == "3"
      assert attr(doc, "#mail", "aria-describedby") == "mail-badge-label"
      assert doc |> Floki.find("#mail-badge-label") |> Floki.text() == "3 unread messages"

      hidden = doc(badge(count: 0))
      assert Floki.find(hidden, ".lvn-badge__count") == []
      assert attr(hidden, "#mail", "aria-describedby") == nil
    end

    test "Badge around a Tooltip: the button is described by the label, then the bubble" do
      tooltip = Widget.new("Tooltip", [id: "tip", message: "Opens your inbox"], [mail()])

      assert attr(doc(badge([count: 3], [tooltip])), "#mail", "aria-describedby") ==
               "mail-badge-label tip-text"
    end

    test "Avatar: <img alt>, role=img with hidden initials, decorative" do
      picture = doc(avatar(label: "Ada", url: "https://example.com/a.png"))
      assert attr(picture, "img", "alt") == "Ada"

      initials = doc(avatar(label: "Grace Hopper", initials: "GH"))
      assert attr(initials, ".lvn-avatar", "role") == "img"
      assert attr(initials, ".lvn-avatar", "aria-label") == "Grace Hopper"
      assert attr(initials, ".lvn-avatar__initials", "aria-hidden") == "true"

      assert attr(doc(avatar(decorative: true)), ".lvn-avatar", "aria-hidden") == "true"

      assert attr(doc(avatar(decorative: true, url: "https://example.com/a.png")), "img", "alt") ==
               ""
    end

    test "progress: valuemin, valuemax, valuenow and valuetext, or busy without a value" do
      for build <- [&linear/1, &circular/1] do
        doc = doc(build.(id: "p", label: "Upload", value: 40, value_text: "40 %"))
        assert attr(doc, "[role=progressbar]", "aria-label") == "Upload"
        assert attr(doc, "[role=progressbar]", "aria-valuemin") == "0"
        assert attr(doc, "[role=progressbar]", "aria-valuemax") == "100"
        assert attr(doc, "[role=progressbar]", "aria-valuenow") == "40"
        assert attr(doc, "[role=progressbar]", "aria-valuetext") == "40 %"
        assert attr(doc, "[role=progressbar]", "aria-busy") == nil

        doc = doc(build.(id: "p"))
        assert attr(doc, "[role=progressbar]", "aria-valuenow") == nil
        assert attr(doc, "[role=progressbar]", "aria-valuetext") == nil
        assert attr(doc, "[role=progressbar]", "aria-busy") == "true"
      end

      assert attr(doc(circular(id: "p")), "svg", "aria-hidden") == "true"
    end

    test "a tree without the new widgets renders as before (Image keeps its markup)" do
      image = Widget.new("Image", asset: "images/logo.png", alt: "Logo")
      refute html!(image) =~ "aria-describedby"
    end
  end

  describe "assert_accessible/2 in every state" do
    test "passes for every snapshot state and for the fixture screen in every state" do
      variants = [
        card([], [text()]),
        card([label: "Account"], [text()]),
        tile(title: "Wi-Fi", subtitle: "Connected", leading_icon: "settings"),
        tile(id: "bt", title: "Bluetooth", subtitle: "On", events: [on_press: "x"]),
        tile(id: "bt", title: "Bluetooth", selected: true, events: [on_press: "x"]),
        tile(id: "bt", title: "Bluetooth", disabled: true, events: [on_press: "x"]),
        tile(id: "wifi", title: "Wi-Fi", action: "open_wifi", events: [on_press: "x"]),
        page([divider(), divider(axis: :vertical), divider(decorative: true)]),
        chip(label: "Beta"),
        chip(id: "py", events: [on_press: "tag"]),
        chip(id: "py", selected: false, events: [on_press: "tag"]),
        chip(id: "py", selected: true, events: [on_press: "tag"]),
        chip(
          id: "ex",
          delete_label: "Remove Python",
          delete_action: "untag",
          events: [on_delete: "x"]
        ),
        chip(
          id: "py",
          disabled: true,
          delete_label: "Remove Python",
          events: [on_press: "tag", on_delete: "x"]
        ),
        badge(count: 3),
        badge(count: 120),
        badge([]),
        badge(count: 0),
        page([
          avatar(label: "Ada", url: "https://example.com/a.png"),
          avatar(label: "Grace Hopper", initials: "GH"),
          avatar(decorative: true)
        ]),
        page([linear(value: 40), linear([]), circular(value: 1), circular([])])
      ]

      for tree <- variants do
        assert assert_accessible(test_state(tree), keymap: keymap())
      end

      base = Map.new(DisplayScreens.initial())

      for assigns <- [
            base,
            %{base | count: 0, upload: nil},
            %{base | chip_disabled: true, py_selected: true, bt_selected: false}
          ] do
        state = test_state(DisplayScreens.tree(assigns))
        assert assert_accessible(state, keymap: DisplayScreens.default_keymap())
      end
    end

    test "a static chip whose only event is the part is not reported as pointer-only" do
      # on_delete belongs to the remove button, not to the text-role chip.
      tree = chip(id: "ex", delete_label: "Remove Python", events: [on_delete: "x"])
      assert accessibility_problems(test_state(tree)) == []
    end
  end

  describe "in a running App (DisplayAppLive)" do
    setup do
      conn =
        build_conn()
        |> Plug.Test.init_test_session(%{})
        |> Plug.Conn.put_req_header("accept", "text/html")

      {:ok, view, _html} = live_isolated(conn, DisplayAppLive)
      send(view.pid, {:observe, self()})
      _ = render(view)
      {:ok, view: view}
    end

    defp assigns(view), do: :sys.get_state(view.pid).socket.assigns

    defp warnings(log), do: length(Regex.scan(~r/DisplayAppLive ignored a widget event/, log))

    defp hook(view, handler, params),
      do: capture_log(fn -> render_hook(view, handler, params) end)

    defp page_doc(view), do: Floki.parse_fragment!(render(view))

    defp shortcut(view, id) do
      case page_doc(view) |> Floki.find(~s(button[phx-value-lvn_widget="#{id}"])) do
        [] -> nil
        buttons -> buttons |> Floki.attribute("aria-keyshortcuts") |> List.first()
      end
    end

    defp delete_shortcut(view) do
      page_doc(view)
      |> Floki.find("button.lvn-chip__delete")
      |> Floki.attribute("aria-keyshortcuts")
      |> List.first()
    end

    defp aria(id) do
      %{aria_keyshortcuts: aria} = Keymap.describe(DisplayScreens.default_keymap(), id, :web)
      aria
    end

    test "on mount every widget is exposed and the page is accessible", %{view: view} do
      assert_widget(view, id: "account", role: :group, name: "Account")
      assert_widget(view, id: "wifi", role: :text, name: "Wi-Fi")
      assert_widget(view, id: "bt", role: :button, name: "Bluetooth", state: [pressed: true])
      assert_widget(view, id: "nfc", role: :button, state: [disabled: true])
      assert_widget(view, id: "rule", role: :separator)
      assert_widget(view, id: "beta", role: :text, name: "Beta")
      assert_widget(view, id: "py", role: :button, state: [pressed: false])
      assert_widget(view, id: "mail", name: "Mail", description: "3 unread messages")
      assert_widget(view, id: "pic", role: :image, name: "Ada Lovelace")
      assert_widget(view, id: "ini", role: :image, name: "Grace Hopper")
      assert_widget(view, id: "upload", role: :progressbar, value: 40, state: [busy: false])
      assert_widget(view, id: "spin", role: :progressbar, name: "Saving", state: [busy: true])
      assert_accessible(view)
    end

    test "tap/2 on a ListTile and a Chip sends on_press; remove/2 sends on_delete", %{view: view} do
      tap(view, "bt")

      assert_receive {:lvn_event, "toggle_bt",
                      %Event{event: :on_press, widget_id: "bt", widget_type: "ListTile"}}

      assert_widget(view, id: "bt", state: [pressed: false])
      assert_widget(view, id: "last", text: "bt")

      tap(view, "py")

      assert_receive {:lvn_event, "toggle_tag",
                      %Event{event: :on_press, widget_id: "py", widget_type: "Chip"}}

      assert_widget(view, id: "py", state: [pressed: true])

      remove(view, "ex")

      assert_receive {:lvn_event, "remove_tag",
                      %Event{event: :on_delete, widget_id: "ex", widget_type: "Chip"}}

      assert_widget(view, id: "last", text: "removed")
      assert_accessible(view)
    end

    test "the helpers refuse what a user could not do, and send nothing", %{view: view} do
      assert_raise ExUnit.AssertionError, ~r/disabled/, fn -> tap(view, "nfc") end
      assert_raise ExUnit.AssertionError, ~r/no bound on_press/, fn -> tap(view, "wifi") end
      assert_raise ExUnit.AssertionError, ~r/no bound on_press/, fn -> tap(view, "ex") end
      assert_raise ExUnit.AssertionError, ~r/no remove button/, fn -> remove(view, "bt") end
      assert_raise ExUnit.AssertionError, ~r/no bound on_delete/, fn -> remove(view, "py") end
      assert_raise ExUnit.AssertionError, ~r/nobody/, fn -> remove(view, "nobody") end
      refute_received {:lvn_event, _, _}
    end

    test "a disabled tile, a disabled chip and a delete_disabled chip are :disabled", %{
      view: view
    } do
      log = hook(view, "nfc", %{"lvn_widget" => "nfc", "lvn_event" => "on_press"})
      assert warnings(log) == 1
      assert log =~ ":disabled"

      send(view.pid, {:assign, chip_disabled: true})
      _ = render(view)

      assert_raise ExUnit.AssertionError, ~r/disabled/, fn -> tap(view, "py") end
      assert_raise ExUnit.AssertionError, ~r/disabled/, fn -> remove(view, "ex") end
      assert_widget(view, id: "py", state: [disabled: true])

      for {handler, id, event} <- [
            {"toggle_tag", "py", "on_press"},
            {"remove_tag", "ex", "on_delete"}
          ] do
        log = hook(view, handler, %{"lvn_widget" => id, "lvn_event" => event})
        assert warnings(log) == 1, id
        assert log =~ ":disabled"
      end

      assert_accessible(view)

      # Only the remove button: the keymap turns its action off.
      send(view.pid, {:assign, chip_disabled: false})
      send(view.pid, {:disable_action, :remove_tag})
      _ = render(view)

      assert [_] = Floki.find(page_doc(view), "button.lvn-chip__delete[disabled]")
      assert_raise ExUnit.AssertionError, ~r/disabled/, fn -> remove(view, "ex") end

      log = hook(view, "remove_tag", %{"lvn_widget" => "ex", "lvn_event" => "on_delete"})
      assert warnings(log) == 1
      assert log =~ ":disabled"
      refute_received {:lvn_event, _, _}
      assert_accessible(view)
    end

    test "hotkeys are shown and send the same %Event{} as the clicks", %{view: view} do
      assert shortcut(view, "bt") == aria(:toggle_bt)
      assert shortcut(view, "py") == aria(:tag_py)
      assert delete_shortcut(view) == aria(:remove_tag)

      assert [_ | _] =
               Floki.find(
                 page_doc(view),
                 ~s(button[phx-value-lvn_widget="bt"] kbd.lvn-hotkey[aria-hidden="true"])
               )

      render_hook(view, "toggle_bt", %{
        "lvn_widget" => "bt",
        "lvn_event" => "on_press",
        "lvn_hotkey" => aria(:toggle_bt)
      })

      assert_receive {:lvn_event, "toggle_bt", by_key}
      tap(view, "bt")
      assert_receive {:lvn_event, "toggle_bt", by_click}
      assert by_key == by_click

      render_hook(view, "remove_tag", %{
        "lvn_widget" => "ex",
        "lvn_event" => "on_delete",
        "lvn_hotkey" => aria(:remove_tag)
      })

      assert_receive {:lvn_event, "remove_tag", by_key}
      remove(view, "ex")
      assert_receive {:lvn_event, "remove_tag", by_click}
      assert by_key == by_click
      assert %Event{event: :on_delete} = by_click
    end

    test "a hotkey claimed for the other button of a chip is rejected", %{view: view} do
      log =
        hook(view, "remove_tag", %{
          "lvn_widget" => "ex",
          "lvn_event" => "on_delete",
          "lvn_hotkey" => aria(:tag_py)
        })

      assert warnings(log) == 1
      refute_received {:lvn_event, _, _}
    end

    test "a remapped hotkey works and the old one is rejected", %{view: view} do
      send(view.pid, {:remap, :remove_tag, "Alt+R"})
      _ = render(view)

      %{aria_keyshortcuts: new} =
        Keymap.describe(assigns(view).keymap, :remove_tag, :web)

      assert delete_shortcut(view) == new

      log =
        hook(view, "remove_tag", %{
          "lvn_widget" => "ex",
          "lvn_event" => "on_delete",
          "lvn_hotkey" => aria(:remove_tag)
        })

      assert warnings(log) == 1
      refute warning_text(log) =~ aria(:remove_tag)
      refute_received {:lvn_event, _, _}

      render_hook(view, "remove_tag", %{
        "lvn_widget" => "ex",
        "lvn_event" => "on_delete",
        "lvn_hotkey" => new
      })

      assert_receive {:lvn_event, "remove_tag", %Event{event: :on_delete}}
    end

    test "a hotkey turned off renders no <kbd> and no aria-keyshortcuts", %{view: view} do
      send(view.pid, {:disable_hotkey, :toggle_bt})
      _ = render(view)

      assert shortcut(view, "bt") == nil
      assert Floki.find(page_doc(view), ~s(button[phx-value-lvn_widget="bt"])) != []
      assert Floki.find(page_doc(view), ~s(button[phx-value-lvn_widget="bt"] kbd)) == []

      log =
        hook(view, "toggle_bt", %{
          "lvn_widget" => "bt",
          "lvn_event" => "on_press",
          "lvn_hotkey" => aria(:toggle_bt)
        })

      assert warnings(log) == 1
      refute_received {:lvn_event, _, _}
    end

    test "Keymap.disable_single_character/1 removes the single-key hotkey of a chip", %{
      view: view
    } do
      assert shortcut(view, "py") == aria(:tag_py)

      send(view.pid, :disable_single_character)
      _ = render(view)

      assert shortcut(view, "py") == nil
      assert shortcut(view, "bt") == aria(:toggle_bt)

      log =
        hook(view, "toggle_tag", %{
          "lvn_widget" => "py",
          "lvn_event" => "on_press",
          "lvn_hotkey" => aria(:tag_py)
        })

      assert warnings(log) == 1
      refute_received {:lvn_event, _, _}
    end

    test "a hotkey for a disabled widget is rejected with :disabled", %{view: view} do
      send(view.pid, {:assign, chip_disabled: true})
      _ = render(view)

      log =
        hook(view, "toggle_tag", %{
          "lvn_widget" => "py",
          "lvn_event" => "on_press",
          "lvn_hotkey" => aria(:tag_py)
        })

      assert warnings(log) == 1
      assert log =~ ":disabled"

      send(view.pid, {:disable_action, :toggle_bt})
      _ = render(view)
      assert_widget(view, id: "bt", state: [disabled: true])

      log =
        hook(view, "toggle_bt", %{
          "lvn_widget" => "bt",
          "lvn_event" => "on_press",
          "lvn_hotkey" => aria(:toggle_bt)
        })

      assert warnings(log) == 1
      assert log =~ ":disabled"
      refute_received {:lvn_event, _, _}
    end

    test "a count or progress change moves no focus (4.1.3)", %{view: view} do
      send(view.pid, {:assign, count: 7, upload: 80})
      html = render(view)

      refute html =~ "data-lvn-focus"
      refute html =~ "autofocus"
      assert_widget(view, id: "mail", description: "7 unread messages")
      assert_widget(view, id: "upload", value: 80)

      send(view.pid, {:assign, count: 0, upload: nil})
      html = render(view)

      refute html =~ "data-lvn-focus"
      refute html =~ "autofocus"
      assert_widget(view, id: "upload", value: nil, state: [busy: true])
      assert_accessible(view)

      tap(view, "mail")
      assert_receive {:lvn_event, "mail", %Event{widget_id: "mail"}}
      assert_accessible(view)
    end
  end

  describe "stylesheet (1.4.1, 1.4.3, 1.4.4, 1.4.10, 1.4.11, 2.2.2, 2.4.7)" do
    setup do
      %{css: File.read!(HTMLRenderer.stylesheet_path())}
    end

    defp rule(css, selector) do
      pattern = ~r/(?:^|\n)\s*#{Regex.escape(selector)}\s*\{([^}]*)\}/

      case Regex.run(pattern, css, capture: :all_but_first) do
        [body] -> body
        nil -> flunk("no rule for #{selector}")
      end
    end

    # The R-032 rules, without comments: from their header comment up to the
    # R-031 overlays.
    defp block(css) do
      [_, rest] = String.split(css, "Display widgets (R-032", parts: 2)
      [block, _] = String.split(rest, "Overlays (R-031", parts: 2)
      String.replace(block, ~r{/\*.*?\*/}s, "")
    end

    @focus ~r/outline:\s*2px solid var\(--lvn-color-focus\);\s*outline-offset:\s*2px;/

    test "every new button class has the shared focus-visible outline", %{css: css} do
      assert rule(css, ".lvn-list-tile--pressable:focus-visible") =~ @focus

      assert rule(css, ".lvn-chip__main:focus-visible,\n.lvn-chip__delete:focus-visible") =~
               @focus
    end

    test "selected and disabled are shown without color alone", %{css: css} do
      assert rule(css, ".lvn-list-tile--selected") =~
               "border-inline-start-color: var(--lvn-color-primary);"

      assert rule(css, ".lvn-list-tile") =~ "border-inline-start-width: 0.25rem;"
      assert rule(css, ".lvn-list-tile--selected .lvn-list-tile__title") =~ "font-weight: 600;"
      assert rule(css, ".lvn-list-tile--disabled") =~ "border-style: dashed;"
      assert rule(css, ".lvn-chip--disabled") =~ "border-style: dashed;"
      assert rule(css, ".lvn-chip__check")

      assert File.read!(Snapshot.path("display/chip_toggle_on")) =~ "lvn-chip__check"
      refute File.read!(Snapshot.path("display/chip_toggle_off")) =~ "lvn-chip__check"
    end

    test "every block class has a rule", %{css: css} do
      for selector <-
            ~w(.lvn-card .lvn-list-tile .lvn-divider .lvn-chip .lvn-badge .lvn-badge__count
               .lvn-avatar .lvn-linear-progress .lvn-linear-progress__track
               .lvn-linear-progress__fill .lvn-circular-progress .lvn-circular-progress__fill) do
        assert rule(css, selector), selector
      end
    end

    test "sizes are relative and no text has a fixed height; text wraps", %{css: css} do
      block = block(css)
      refute block =~ ~r/(^|[\s;{])height\s*:/
      refute block =~ ~r/(block-size|font-size)\s*:\s*[\d.]+px/
      refute block =~ ~r/(^|[\s;{])(max-block-size)\s*:/

      for selector <- ~w(.lvn-list-tile__title .lvn-list-tile__subtitle .lvn-chip) do
        assert rule(css, selector) =~ "overflow-wrap: anywhere;", selector
      end
    end

    test "animations are declared only inside prefers-reduced-motion: no-preference", %{css: css} do
      block = block(css)

      [still, moving] =
        String.split(block, "@media (prefers-reduced-motion: no-preference)", parts: 2)

      refute still =~ ~r/animation|transition|@keyframes/
      assert moving =~ ~r/\.lvn-linear-progress--indeterminate[^{]*\{\s*animation:/
      assert moving =~ ~r/\.lvn-circular-progress--indeterminate[^{]*\{\s*animation:/

      # Without motion the indeterminate widgets still show a static pattern.
      assert rule(css, ".lvn-linear-progress--indeterminate .lvn-linear-progress__fill") =~
               "repeating-linear-gradient("

      assert rule(css, ".lvn-circular-progress--indeterminate .lvn-circular-progress__fill") =~
               "stroke-dasharray: 75 100;"
    end

    test "colors come only from --lvn-color-* tokens", %{css: css} do
      block = block(css)
      refute block =~ ~r/#[0-9a-fA-F]{3,6}\b/
      refute block =~ ~r/rgba?\(|hsla?\(/

      used =
        Regex.scan(~r/var\((--lvn-color-[a-z-]+)\)/, block)
        |> Enum.map(&List.last/1)
        |> Enum.uniq()
        |> Enum.sort()

      assert used ==
               ~w(--lvn-color-background --lvn-color-border --lvn-color-focus --lvn-color-on-primary
                  --lvn-color-primary --lvn-color-surface --lvn-color-text)
    end
  end

  describe "contrast (1.4.3, 1.4.11)" do
    test "every pair the widgets use passes in the light and dark default themes" do
      for variant <- [:light, :dark] do
        c = Theme.effective_colors(Theme.default(), variant)

        for bg <- [c.background, c.surface] do
          # ListTile, Chip and progress label text (1.4.3).
          assert Theme.contrast_ratio(c.text, bg) >= 4.5, "#{variant} text on #{bg}"
          # Divider line, Card border, Chip outline, progress track outline (1.4.11).
          assert Theme.contrast_ratio(c.border, bg) >= 3.0, "#{variant} border on #{bg}"
          # Focus outline (1.4.11).
          assert Theme.contrast_ratio(c.focus, bg) >= 3.0, "#{variant} focus on #{bg}"
          # Progress fill against its track (surface) and the page (1.4.11).
          assert Theme.contrast_ratio(c.primary, bg) >= 3.0, "#{variant} primary on #{bg}"
        end

        # Badge count and Avatar initials (1.4.3).
        assert Theme.contrast_ratio(c.on_primary, c.primary) >= 4.5, "#{variant} on-primary"
      end
    end
  end

  defp warning_text(log) do
    log
    |> String.split("\n")
    |> Enum.filter(&(&1 =~ "[warning]" and &1 =~ "DisplayAppLive"))
    |> Enum.join("\n")
  end
end
