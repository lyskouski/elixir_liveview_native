defmodule LiveViewNative.UI.Widgets.OverlaysTest do
  # Dialog, DialogAction, BottomSheet, Snackbar and Tooltip
  # (docs/adr/R-031.md): definitions, structure errors, exact HTML
  # (snapshots in test/fixtures/html_renderer/overlays/), render errors,
  # TestRenderer roles, names, states and descriptions, accessibility in
  # every state, and the stylesheet.
  use ExUnit.Case, async: true
  use LiveViewNative.UI.Test

  import LiveViewNative.UI.Snapshot, only: [assert_snapshot: 2]

  alias LiveViewNative.UI.{
    Action,
    Contrast,
    HTMLRenderer,
    Snapshot,
    Theme,
    TestRenderer,
    Widget,
    WidgetDef,
    Widgets
  }

  alias LiveViewNative.UI.Action.Keymap

  @modules [
    Widgets.Dialog,
    Widgets.DialogAction,
    Widgets.BottomSheet,
    Widgets.Snackbar,
    Widgets.Tooltip
  ]

  # Builders

  defp text(t \\ "The file is removed for good."), do: Widget.new("Text", [], [t])

  defp opener(id \\ "delete"),
    do: Widget.new("Button", id: id, label: "Delete", events: [on_press: "ask"])

  defp action(value, opts \\ []) do
    Widget.new(
      "DialogAction",
      Keyword.merge([label: String.capitalize(value), value: value], opts)
    )
  end

  defp dialog(props \\ [], children \\ [text(), action("cancel"), action("delete")]) do
    Widget.new(
      "Dialog",
      Keyword.merge(
        [
          id: "confirm",
          title: "Delete file?",
          opener: "delete",
          events: [on_result: "answer", on_dismiss: "close"]
        ],
        props
      ),
      children
    )
  end

  defp sheet(props \\ [], children \\ [text("Options")]) do
    Widget.new(
      "BottomSheet",
      Keyword.merge(
        [id: "options", title: "Options", opener: "more", events: [on_dismiss: "close_sheet"]],
        props
      ),
      children
    )
  end

  defp more, do: Widget.new("Button", id: "more", label: "More", events: [on_press: "more"])

  defp snackbar(props \\ []) do
    Widget.new(
      "Snackbar",
      Keyword.merge(
        [id: "saved", message: "Saved", events: [on_dismiss: "close_snackbar"]],
        props
      )
    )
  end

  defp tooltip(props \\ [], children \\ [opener()]) do
    Widget.new(
      "Tooltip",
      Keyword.merge([id: "tip", message: "Removes the file for good"], props),
      children
    )
  end

  defp page(children), do: Widget.new("Column", [], children)

  defp keymap do
    {:ok, keymap} =
      Keymap.new([
        Action.new!(id: :confirm_delete, label: "Delete", hotkeys: %{web: "Alt+D"}),
        Action.new!(id: :undo, label: "Undo", hotkeys: %{web: "Alt+Z"})
      ])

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

  defp attr(doc, selector, name) do
    case doc |> Floki.find(selector) |> Floki.attribute(name) do
      [value] -> value
      [] -> nil
    end
  end

  defp test_state(tree, opts \\ []) do
    assert {:ok, state} = TestRenderer.render(tree, Keyword.put(opts, :defs, Widgets.core()))
    state
  end

  defp info(state, id), do: Enum.find(TestRenderer.accessibility(state), &(&1.id == id))

  describe "definitions" do
    test "types, props, events and accessibility follow the ADR" do
      defs = Map.new(@modules, &{&1.__widget_def__().type, &1.__widget_def__()})

      assert Map.keys(defs) |> Enum.sort() ==
               ~w(BottomSheet Dialog DialogAction Snackbar Tooltip)

      props = fn type -> Enum.map(defs[type].props, &{&1.name, &1.required, &1.default}) end

      assert props.("Dialog") == [
               {:title, true, nil},
               {:open, false, false},
               {:opener, false, nil},
               {:dismissible, false, true},
               {:close_label, false, "Close"}
             ]

      assert props.("DialogAction") == [
               {:label, true, nil},
               {:value, true, nil},
               {:disabled, false, false},
               {:action, false, nil}
             ]

      assert props.("BottomSheet") == [
               {:title, true, nil},
               {:open, false, false},
               {:opener, false, nil},
               {:dismissible, false, true},
               {:close_label, false, "Close"}
             ]

      assert props.("Snackbar") == [
               {:message, true, nil},
               {:open, false, false},
               {:action_label, false, nil},
               {:action, false, nil},
               {:action_disabled, false, false},
               {:duration, false, 6000},
               {:close_label, false, "Dismiss"}
             ]

      assert props.("Tooltip") == [{:message, true, nil}, {:open, false, nil}]

      assert Map.keys(defs["Dialog"].events) |> Enum.sort() == [:on_dismiss, :on_result]
      assert Map.keys(defs["DialogAction"].events) == []
      assert Map.keys(defs["BottomSheet"].events) == [:on_dismiss]
      assert Map.keys(defs["Snackbar"].events) |> Enum.sort() == [:on_action, :on_dismiss]
      assert Map.keys(defs["Tooltip"].events) == [:on_dismiss]

      roles = Map.new(defs, fn {type, d} -> {type, d.accessibility.role} end)

      assert roles == %{
               "Dialog" => :dialog,
               "DialogAction" => :button,
               "BottomSheet" => :dialog,
               "Snackbar" => :status,
               "Tooltip" => :tooltip
             }
    end

    test "Widgets.core/0 has the five overlays right before the eight R-032 display widgets" do
      # R-033 appends three implicit animation widgets after them, and
      # R-034 the GestureDetector.
      assert Widgets.core() |> Enum.take(-17) |> Enum.take(5) == @modules
    end

    test "each moduledoc has an Accessibility section and points at the ADR" do
      for module <- @modules ++ [LiveViewNative.UI.Overlay] do
        {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(module)
        assert doc =~ "docs/adr/R-031.md", inspect(module)
      end

      for module <- @modules do
        {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(module)
        assert doc =~ "## Accessibility", inspect(module)
      end
    end

    test "Widgets moduledoc lists each, points at the ADR and says the widget items are done" do
      {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(Widgets)
      for module <- @modules, do: assert(doc =~ inspect(module))
      assert doc =~ "docs/adr/R-031.md"
      # R-034 added the GestureDetector, the last widget item.
      assert doc =~ "all widget items through R-034 are in place"
    end

    test "WidgetDef knows the role :tooltip; Event knows :closed and :inert" do
      {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(WidgetDef)
      assert doc =~ ":tooltip"

      {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(LiveViewNative.UI.Event)
      assert doc =~ ":closed"
      assert doc =~ ":inert"
    end

    test "no platform term in the widget files or in Overlay" do
      for module <- @modules ++ [LiveViewNative.UI.Overlay] do
        source = module.__info__(:compile)[:source] |> List.to_string() |> File.read!()
        refute source =~ ~r/SwiftUI|Jetpack|:web\b|:ios\b|:android\b|:desktop\b/, inspect(module)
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

    test "a valid page with every overlay passes, open or closed" do
      for open <- [false, true] do
        tree =
          page([
            tooltip(),
            more(),
            dialog(open: open),
            sheet(),
            snackbar(open: open),
            tooltip([id: "t2", open: open, events: [on_dismiss: "hide"]], [
              Widget.new("Button", id: "b2", label: "Go", events: [on_press: "go"])
            ])
          ])

        assert {:ok, _} = validate(tree)
      end
    end

    test "a blank title, label, value, message or close label is :blank_prop" do
      for blank <- ["", "  "] do
        assert :blank_prop in reasons(page([opener(), dialog(title: blank)]))
        assert :blank_prop in reasons(page([opener(), dialog(close_label: blank)]))

        assert :blank_prop in reasons(page([opener(), dialog([], [action("ok", label: blank)])]))

        assert :blank_prop in reasons(page([opener(), dialog([], [action("ok", value: blank)])]))

        assert :blank_prop in reasons(page([more(), sheet(title: blank)]))
        assert :blank_prop in reasons(snackbar(message: blank))
        assert :blank_prop in reasons(snackbar(action_label: blank))
        assert :blank_prop in reasons(tooltip(message: blank))
      end
    end

    test "a DialogAction outside a Dialog is :misplaced_item" do
      assert [%{reason: :misplaced_item, path: [0]}] = errors(page([action("ok")]))

      assert [%{reason: :misplaced_item, path: [1, 0]}] =
               errors(page([more(), sheet([], [action("ok")])]))
    end

    test "a Dialog without a DialogAction is :too_few_items" do
      assert [%{reason: :too_few_items, path: [1], field: :children}] =
               errors(page([opener(), dialog([], [text()])]))
    end

    test "two actions with one value are :duplicate_value with first_path" do
      tree = page([opener(), dialog([], [text(), action("ok"), action("ok", label: "Fine")])])
      assert [%{reason: :duplicate_value, path: [1, 2], first_path: [1, 1]}] = errors(tree)
    end

    test "content after an action is :actions_not_last, on the first misplaced child" do
      tree = page([opener(), dialog([], [action("ok"), text(), text("More")])])
      assert [%{reason: :actions_not_last, path: [1, 1]}] = errors(tree)
    end

    test "a dialog that can't be dismissed and has no enabled action is :no_way_out" do
      tree =
        page([opener(), dialog([dismissible: false], [action("ok", disabled: true)])])

      assert [%{reason: :no_way_out, path: [1], prop: :dismissible}] = errors(tree)

      assert {:ok, _} =
               validate(page([opener(), dialog([dismissible: false], [action("ok")])]))

      assert {:ok, _} =
               validate(page([opener(), dialog([], [action("ok", disabled: true)])]))
    end

    test "an opener that is not a pressable button is :unknown_opener, naming the type" do
      for {tree, type} <- [
            {page([opener(), dialog(opener: "nobody")]), "Dialog"},
            {page([more(), sheet(opener: "nobody")]), "BottomSheet"},
            {page([Widget.new("Text", [id: "delete"], ["x"]), dialog()]), "Dialog"}
          ] do
        assert [%{reason: :unknown_opener, prop: :opener, message: message}] = errors(tree)
        assert message =~ "#{type}'s :opener"
      end
    end

    test "a Tooltip around text, a non-focusable widget or two children is :invalid_child" do
      for children <- [
            ["Delete"],
            [text()],
            [opener(), more()],
            []
          ] do
        assert [%{reason: :invalid_child, field: :children}] = errors(tooltip([], children))
      end
    end

    test "a Snackbar duration below 4000 ms is :duration_too_short" do
      assert [%{reason: :duration_too_short, prop: :duration}] =
               errors(snackbar(duration: 3999))

      assert {:ok, _} = validate(snackbar(duration: 4000))
      assert {:ok, _} = validate(snackbar(duration: :infinity))
      assert {:error, _} = validate(snackbar(duration: :forever))
    end

    test "a modal inside a modal is :nested_overlay" do
      tree = page([opener(), dialog([], [sheet(opener: nil), action("ok")])])
      assert [%{reason: :nested_overlay, path: [1, 0], field: :type}] = errors(tree)

      tree = page([more(), sheet([], [dialog(opener: nil)])])
      assert [%{reason: :nested_overlay, path: [1, 0], field: :type}] = errors(tree)
    end

    test "two open modals are :stacked_modal on the second, with first_path" do
      tree = page([opener(), more(), dialog(open: true), sheet(open: true)])

      assert [%{reason: :stacked_modal, path: [3], prop: :open, first_path: [2]}] =
               errors(tree)

      assert {:ok, _} = validate(page([opener(), more(), dialog(open: true), sheet()]))
    end
  end

  describe "exact HTML (snapshots)" do
    test "an open dialog" do
      assert_snapshot(html!(page([opener(), dialog(open: true)])), "overlays/dialog_open")
    end

    test "a dialog that can't be dismissed" do
      html = html!(page([opener(), dialog(open: true, dismissible: false)]))
      assert_snapshot(html, "overlays/dialog_not_dismissible")
    end

    test "a disabled action" do
      tree =
        page([
          opener(),
          dialog([open: true], [text(), action("cancel"), action("delete", disabled: true)])
        ])

      assert_snapshot(html!(tree), "overlays/dialog_action_disabled")
    end

    test "an action with a hotkey" do
      tree =
        page([
          opener(),
          dialog([open: true], [
            text(),
            action("cancel"),
            action("delete", action: "confirm_delete")
          ])
        ])

      assert_snapshot(html!(tree, keymap: keymap()), "overlays/dialog_action_hotkey")
    end

    test "an open bottom sheet" do
      assert_snapshot(html!(page([more(), sheet(open: true)])), "overlays/bottom_sheet_open")
    end

    test "a closed, an open and an action snackbar" do
      assert_snapshot(html!(snackbar()), "overlays/snackbar_closed")
      assert_snapshot(html!(snackbar(open: true)), "overlays/snackbar_open")

      tree =
        snackbar(
          open: true,
          message: "File deleted",
          action_label: "Undo",
          action: "undo",
          events: [on_action: "undo", on_dismiss: "close_snackbar"]
        )

      assert_snapshot(html!(tree, keymap: keymap()), "overlays/snackbar_action")
    end

    test "an automatic and an open server-mode tooltip" do
      assert_snapshot(html!(tooltip()), "overlays/tooltip_auto")

      html = html!(tooltip(open: true, events: [on_dismiss: "hide"]))
      assert_snapshot(html, "overlays/tooltip_server_open")
    end

    test "an opener of an open and of a closed dialog" do
      open = page([opener(), dialog([open: true], [action("ok")])])
      assert_snapshot(html!(open), "overlays/opener_open")
      assert_snapshot(html!(page([opener(), dialog()])), "overlays/opener_closed")
    end

    test "the existing snapshots are unchanged and the new ones sit apart" do
      names = Enum.map(Snapshot.all(), &elem(&1, 0))
      refute Enum.any?(names, &(&1 =~ ~r/dialog|sheet|snackbar|tooltip|opener/))

      files =
        Snapshot.dir()
        |> Path.join("overlays/*.html")
        |> Path.wildcard()
        |> Enum.map(&Path.basename(&1, ".html"))
        |> Enum.sort()

      assert files == ~w(
               bottom_sheet_open dialog_action_disabled dialog_action_hotkey dialog_not_dismissible
               dialog_open opener_closed opener_open snackbar_action snackbar_closed snackbar_open
               tooltip_auto tooltip_server_open
             )
    end
  end

  describe "exact HTML (attributes)" do
    test "a closed dialog or sheet renders nothing; the opener is collapsed" do
      doc = parse(html!(page([opener(), dialog(), more(), sheet()])))
      assert Floki.find(doc, "dialog") == []
      assert attr(doc, "#delete", "aria-haspopup") == "dialog"
      assert attr(doc, "#delete", "aria-expanded") == "false"
      assert attr(doc, "#delete", "aria-controls") == nil
      assert attr(doc, "#more", "aria-expanded") == "false"
    end

    test "an open dialog is a labelled modal with scrim, title, close, content and actions" do
      doc = parse(html!(page([opener(), dialog(open: true)])))

      assert attr(doc, "dialog#confirm", "aria-modal") == "true"
      assert attr(doc, "dialog#confirm", "aria-labelledby") == "confirm-title"
      assert attr(doc, "dialog#confirm", "data-lvn-dismissible") == "true"
      assert attr(doc, "#delete", "aria-expanded") == "true"
      assert attr(doc, "#delete", "aria-controls") == "confirm"
      assert doc |> Floki.find("h2#confirm-title") |> Floki.text() == "Delete file?"

      assert attr(doc, ".lvn-dialog__scrim", "tabindex") == "-1"
      assert attr(doc, ".lvn-dialog__scrim", "aria-hidden") == "true"
      assert attr(doc, ".lvn-dialog__close", "aria-label") == nil
      assert doc |> Floki.find(".lvn-dialog__close") |> Floki.text() =~ "Close"

      values =
        doc
        |> Floki.find(".lvn-dialog__actions button")
        |> Enum.flat_map(&Floki.attribute(&1, "value"))

      assert values == ["cancel", "delete"]
      assert doc |> Floki.find(".lvn-dialog__content") |> Floki.text() =~ "removed for good"
    end

    test "the close button carries the close label" do
      doc = parse(html!(page([opener(), dialog(open: true, close_label: "Keep file")])))
      assert doc |> Floki.find(".lvn-dialog__close") |> Floki.text() =~ "Keep file"
    end

    test "a sheet always has a close button, also when it is not dismissible" do
      doc = parse(html!(page([more(), sheet(open: true, dismissible: false)])))
      assert [_] = Floki.find(doc, "dialog#options .lvn-dialog__close")
      assert Floki.find(doc, "dialog#options .lvn-dialog__scrim") == []
      assert attr(doc, "dialog#options", "class") == "lvn-dialog lvn-sheet"
    end

    test "a snackbar region is always present and gets the duration only without an action" do
      closed = parse(html!(snackbar()))
      assert attr(closed, "#saved", "role") == "status"
      assert Floki.text(closed) == ""

      assert attr(parse(html!(snackbar(open: true))), "#saved", "data-lvn-duration") == "6000"

      assert attr(
               parse(html!(snackbar(open: true, duration: :infinity))),
               "#saved",
               "data-lvn-duration"
             ) ==
               nil

      with_action =
        snackbar(
          open: true,
          action_label: "Undo",
          events: [on_action: "undo", on_dismiss: "close_snackbar"]
        )

      assert attr(parse(html!(with_action)), "#saved", "data-lvn-duration") == nil
    end

    test "the tooltip child is described by the bubble" do
      doc = parse(html!(tooltip()))
      assert attr(doc, "#delete", "aria-describedby") == "tip-text"
      assert attr(doc, "#tip-text", "role") == "tooltip"
      assert attr(doc, "#tip-text", "hidden") != nil
      assert attr(doc, "#tip", "data-lvn-mode") == "auto"
    end

    test "an error message and the tooltip both describe a field" do
      field =
        Widget.new("TextField",
          id: "name",
          label: "Name",
          value: "",
          error: "Enter a name",
          events: [on_change: "set"]
        )

      doc = parse(html!(tooltip([], [field])))
      [described] = doc |> Floki.find("#name") |> Floki.attribute("aria-describedby")
      assert described |> String.split() |> Enum.sort() == Enum.sort(["name-error", "tip-text"])
    end
  end

  describe "render errors" do
    test "an overlay without an id is :missing_id" do
      for widget <- [dialog(), sheet(opener: nil), snackbar(), tooltip()] do
        no_id = %{widget | id: nil}
        siblings = if widget.type == "Dialog", do: [opener()], else: []

        assert Enum.any?(html_errors(page(siblings ++ [no_id])), &(&1.reason == :missing_id)),
               widget.type
      end
    end

    test "a dismissible dialog, a sheet, a snackbar or a server tooltip without on_dismiss" do
      cases = [
        page([opener(), dialog(events: [on_result: "answer"])]),
        page([more(), sheet(events: [])]),
        snackbar(events: []),
        tooltip(open: false)
      ]

      for tree <- cases do
        assert Enum.any?(html_errors(tree), &(&1.reason == :dialog_without_on_dismiss))
      end

      assert {:ok, _} =
               HTMLRenderer.render(
                 page([opener(), dialog(dismissible: false, events: [on_result: "answer"])]),
                 []
               )

      assert {:ok, _} = HTMLRenderer.render(tooltip(), [])
    end

    test "a dialog without on_result is :dialog_without_on_result" do
      tree = page([opener(), dialog(events: [on_dismiss: "close"])])
      assert [%{reason: :dialog_without_on_result}] = html_errors(tree)
    end

    test "a snackbar with an action label but no on_action is :action_without_on_action" do
      tree = snackbar(action_label: "Undo")
      assert [%{reason: :action_without_on_action}] = html_errors(tree)
    end

    test "an unknown action on a DialogAction or a Snackbar is :unknown_action" do
      tree = page([opener(), dialog([], [action("ok", action: "nope")])])
      assert Enum.any?(html_errors(tree, keymap: keymap()), &(&1.reason == :unknown_action))

      tree =
        snackbar(
          action_label: "Undo",
          action: "nope",
          events: [on_action: "undo", on_dismiss: "close"]
        )

      assert Enum.any?(html_errors(tree, keymap: keymap()), &(&1.reason == :unknown_action))
    end
  end

  describe "TestRenderer roles, names, states and descriptions (1.3.1, 4.1.2)" do
    test "a closed dialog and sheet and their content are absent" do
      state = test_state(page([opener(), dialog(), more(), sheet()]))
      ids = state |> TestRenderer.accessibility() |> Enum.map(& &1.id)
      refute "confirm" in ids
      refute "options" in ids
      assert info(state, "delete").state[:expanded] == false
      assert info(state, "more").state[:expanded] == false
    end

    test "an open dialog is a :dialog named by its title; the rest of the page is hidden" do
      state =
        test_state(page([Widget.new("Text", [id: "t"], ["x"]), opener(), dialog(open: true)]))

      assert %{role: :dialog, name: "Delete file?", hidden: false} = info(state, "confirm")
      assert %{hidden: true} = info(state, "t")
      assert %{hidden: true} = info(state, "delete")

      actions =
        state |> TestRenderer.accessibility() |> Enum.filter(&(&1.type == "DialogAction"))

      assert Enum.map(actions, &{&1.role, &1.name, &1.hidden}) == [
               {:button, "Cancel", false},
               {:button, "Delete", false}
             ]
    end

    test "an open sheet's opener is expanded until hidden by the modal" do
      state = test_state(page([more(), sheet(open: true)]))
      assert %{role: :dialog, name: "Options"} = info(state, "options")
      assert %{hidden: true} = info(state, "more")
    end

    test "a snackbar is a :status, nameless while closed" do
      assert %{role: :status, name: nil} = info(test_state(snackbar()), "saved")
      assert %{role: :status, name: "Saved"} = info(test_state(snackbar(open: true)), "saved")
    end

    test "a tooltip describes its child, after the child's own description" do
      state = test_state(tooltip())
      assert %{role: :tooltip, name: "Removes the file for good"} = info(state, "tip")
      assert %{name: "Delete", description: "Removes the file for good"} = info(state, "delete")

      field =
        Widget.new("TextField",
          id: "name",
          label: "Name",
          value: "",
          error: "Enter a name",
          events: [on_change: "set"]
        )

      state = test_state(tooltip([], [field]))
      assert info(state, "name").description == "Enter a name Removes the file for good"
    end

    test "a closed server tooltip is absent, its child is not" do
      state = test_state(tooltip(open: false, events: [on_dismiss: "hide"]))
      refute info(state, "tip")
      assert %{role: :button, name: "Delete"} = info(state, "delete")

      state = test_state(tooltip(open: true, events: [on_dismiss: "hide"]))
      assert %{role: :tooltip} = info(state, "tip")
    end

    test "assert_widget/2 reads the new roles and states" do
      state = test_state(page([opener(), dialog(open: true)]))
      assert_widget(state, id: "confirm", role: :dialog, name: "Delete file?")

      state = test_state(page([opener(), dialog()]))
      assert_widget(state, id: "delete", state: [expanded: false])
    end

    # Audit R-035: a closed overlay has no accessibility node, and
    # assert_widget/2 raised a KeyError instead of saying so.
    test "assert_widget/2 says a closed overlay is not exposed, instead of crashing" do
      closed = [
        page([opener(), dialog()]),
        page([more(), sheet()]),
        page([tooltip(open: false, events: [on_dismiss: "hide"])])
      ]

      for {tree, id} <- Enum.zip(closed, ["confirm", "options", "tip"]) do
        error =
          assert_raise ExUnit.AssertionError, fn ->
            assert_widget(test_state(tree), id: id, role: :dialog)
          end

        assert error.message =~ "not exposed to assistive technology"
        assert assert_widget(test_state(tree), id: id).id == id
      end
    end
  end

  describe "assert_accessible/2 in every state" do
    test "passes for closed, open, not dismissible, disabled, sheet, snackbar and tooltips" do
      variants = [
        page([tooltip(), dialog()]),
        page([tooltip(), dialog(open: true)]),
        page([opener(), dialog(open: true, dismissible: false)]),
        page([
          opener(),
          dialog([open: true], [text(), action("cancel"), action("delete", disabled: true)])
        ]),
        page([
          opener(),
          dialog([open: true], [
            text(),
            action("cancel"),
            action("delete", action: "confirm_delete")
          ])
        ]),
        page([more(), sheet(open: true)]),
        snackbar(),
        snackbar(open: true),
        snackbar(
          open: true,
          action_label: "Undo",
          action: "undo",
          events: [on_action: "undo", on_dismiss: "close"]
        ),
        tooltip(open: true, events: [on_dismiss: "hide"]),
        tooltip(open: false, events: [on_dismiss: "hide"])
      ]

      for tree <- variants do
        assert assert_accessible(test_state(tree), keymap: keymap())
      end
    end
  end

  describe "stylesheet (1.4.1, 1.4.3, 1.4.4, 1.4.10, 1.4.11, 1.4.13, 2.4.7)" do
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
      [_, rest] = String.split(css, "Overlays (R-031", parts: 2)
      rest
    end

    test "every new button class shares the focus-visible ring", %{css: css} do
      body =
        rule(
          css,
          ".lvn-dialog__close:focus-visible,\n.lvn-dialog__action:focus-visible,\n" <>
            ".lvn-snackbar__action:focus-visible,\n.lvn-snackbar__close:focus-visible"
        )

      assert body =~ ~r/outline:\s*2px solid var\(--lvn-color-focus\);/
      assert rule(css, ".lvn-dialog:focus-visible") =~ "var(--lvn-color-focus)"
    end

    test "panels have a border, a maximum size and scroll inside", %{css: css} do
      body = rule(css, ".lvn-dialog__panel")
      assert body =~ ~r/border:\s*1px solid var\(--lvn-color-border\);/
      assert body =~ "max-inline-size: min(100% - 2rem, 35rem);"
      assert body =~ "max-block-size: calc(100dvh - 2rem);"
      assert body =~ "overflow: auto;"

      assert rule(css, ".lvn-snackbar--open") =~ "var(--lvn-color-border)"
      assert rule(css, ".lvn-tooltip__bubble") =~ "var(--lvn-color-border)"
    end

    test "a disabled action is shown without color alone", %{css: css} do
      body = rule(css, ".lvn-dialog__action--disabled")
      assert body =~ "border-style: dashed;"
      assert body =~ "text-decoration: line-through;"
    end

    test "every class the ADR lists has a rule", %{css: css} do
      for selector <-
            ~w(.lvn-dialog .lvn-dialog__scrim .lvn-dialog__panel .lvn-dialog__title
               .lvn-dialog__close .lvn-dialog__action--disabled .lvn-snackbar
               .lvn-tooltip__bubble) do
        assert rule(css, selector)
      end

      assert css =~ ".lvn-sheet .lvn-dialog__panel"
      assert css =~ ".lvn-snackbar__action"
    end

    test "sizes are relative, no text container has a fixed height and nothing moves", %{css: css} do
      block = block(css)
      refute block =~ ~r/(^|[\s;{])height\s*:/
      refute block =~ ~r/font-size:\s*[\d.]+px/
      refute block =~ ~r/(^|[\s;{])(transition|animation)[a-z-]*\s*:/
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
               ~w(--lvn-color-background --lvn-color-border --lvn-color-focus --lvn-color-surface --lvn-color-text)
    end

    test "the tokens it uses reach the contrast minimums in the light and dark themes" do
      for variant <- [:light, :dark] do
        c = Theme.effective_colors(%Theme{}, variant)

        # Title, content, buttons, snackbar and bubble text (1.4.3).
        for bg <- [c.background, c.surface] do
          assert Contrast.ratio(c.text, bg) >= 4.5, "#{variant} text on #{bg}"
          # Panel, button, snackbar and bubble borders, focus ring (1.4.11).
          assert Contrast.ratio(c.border, bg) >= 3.0, "#{variant} border on #{bg}"
          assert Contrast.ratio(c.focus, bg) >= 3.0, "#{variant} focus on #{bg}"
        end
      end
    end
  end
end
