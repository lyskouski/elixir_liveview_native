defmodule LiveViewNative.UI.OverlayTest do
  # The pure overlay rules (docs/adr/R-031.md, D4).
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.{Event, Overlay, Widget}

  doctest LiveViewNative.UI.Overlay

  defp button(id), do: Widget.new("Button", id: id, label: id, events: [on_press: id])

  defp action(value, opts \\ []),
    do: Widget.new("DialogAction", [label: value, value: value] ++ opts)

  defp dialog(props, children \\ [action("ok")]),
    do: Widget.new("Dialog", [id: "d", title: "Sure?", opener: "open"] ++ props, children)

  defp sheet(props, children \\ [button("inside")]),
    do: Widget.new("BottomSheet", [id: "s", title: "More", opener: "more"] ++ props, children)

  defp tooltip(props, child),
    do: Widget.new("Tooltip", [id: "t", message: "Hint"] ++ props, [child])

  defp page(children), do: Widget.new("Column", [id: "page"], children)

  describe "open?/1 and open_modal/1" do
    test "only open: true on an overlay counts" do
      assert Overlay.open?(dialog(open: true))
      refute Overlay.open?(dialog([]))
      refute Overlay.open?(tooltip([], button("b")))
      assert Overlay.open?(tooltip([open: true], button("b")))
      refute Overlay.open?(Widget.new("Drawer", open: true))
      refute Overlay.open?("text")
    end

    test "open_modal/1 finds the open Dialog or BottomSheet in pre-order" do
      assert Overlay.open_modal(page([button("open"), dialog(open: true)])).id == "d"
      assert Overlay.open_modal(page([button("more"), sheet(open: true)])).id == "s"
      assert Overlay.open_modal(page([dialog([]), sheet([])])) == nil

      snackbar = Widget.new("Snackbar", id: "n", message: "Saved", open: true)
      assert Overlay.open_modal(page([snackbar])) == nil
    end
  end

  describe "check_event/2" do
    test ":closed for a closed overlay and for a widget inside it" do
      tree =
        page([
          button("open"),
          dialog([], [Widget.new("Text", [], ["x"]), action("ok")]),
          sheet([])
        ])

      assert Overlay.check_event(tree, "d") == {:error, :closed}
      assert Overlay.check_event(tree, "s") == {:error, :closed}
      assert Overlay.check_event(tree, "inside") == {:error, :closed}
    end

    test ":closed for a closed snackbar and an automatic or hidden tooltip, :ok for its child" do
      snackbar = Widget.new("Snackbar", id: "n", message: "Saved")
      assert Overlay.check_event(page([snackbar]), "n") == {:error, :closed}

      auto = page([tooltip([], button("child"))])
      assert Overlay.check_event(auto, "t") == {:error, :closed}
      assert Overlay.check_event(auto, "child") == :ok

      hidden = page([tooltip([open: false], button("child"))])
      assert Overlay.check_event(hidden, "t") == {:error, :closed}
      assert Overlay.check_event(hidden, "child") == :ok

      shown = page([tooltip([open: true], button("child"))])
      assert Overlay.check_event(shown, "t") == :ok
    end

    test ":inert for anything outside the open modal; :ok inside it" do
      snackbar = Widget.new("Snackbar", id: "n", message: "Saved", open: true)

      tree =
        page([
          button("more"),
          snackbar,
          tooltip([], button("child")),
          sheet([open: true], [button("inside")])
        ])

      assert Overlay.check_event(tree, "more") == {:error, :inert}
      assert Overlay.check_event(tree, "n") == {:error, :inert}
      assert Overlay.check_event(tree, "child") == {:error, :inert}
      assert Overlay.check_event(tree, "page") == {:error, :inert}
      assert Overlay.check_event(tree, "s") == :ok
      assert Overlay.check_event(tree, "inside") == :ok
    end

    test ":ok for an unknown id or a non-binary id" do
      assert Overlay.check_event(page([dialog(open: true)]), "nobody") == :ok
      assert Overlay.check_event(page([dialog(open: true)]), nil) == :ok
    end
  end

  describe "check_request/2 and check_result/2" do
    test "on_result goes through check_result/2" do
      dialog = dialog([], [action("cancel"), action("delete", disabled: true)])
      result = &%Event{event: :on_result, widget_id: "d", value: &1}

      assert Overlay.check_request(dialog, result.("cancel")) == :ok
      assert Overlay.check_request(dialog, result.("delete")) == {:error, :disabled}
      assert Overlay.check_request(dialog, result.("forged")) == {:error, :invalid_value}
      assert Overlay.check_request(dialog, result.(nil)) == {:error, :invalid_value}
      assert Overlay.check_result(dialog, 42) == {:error, :invalid_value}
    end

    test "on_dismiss of a dialog that can't be dismissed is :unbound_event" do
      dismiss = %Event{event: :on_dismiss, widget_id: "d"}

      assert Overlay.check_request(dialog(dismissible: false), dismiss) ==
               {:error, :unbound_event}

      assert Overlay.check_request(dialog([]), dismiss) == :ok

      # A sheet's close button is always there, so its on_dismiss is fine.
      assert Overlay.check_request(sheet(dismissible: false), %{dismiss | widget_id: "s"}) == :ok
    end

    test "on_action of a snackbar needs an enabled action" do
      press = %Event{event: :on_action, widget_id: "n"}
      snackbar = &Widget.new("Snackbar", [id: "n", message: "Saved", open: true] ++ &1)

      assert Overlay.check_request(snackbar.([]), press) == {:error, :unbound_event}

      assert Overlay.check_request(snackbar.(action_label: "  "), press) ==
               {:error, :unbound_event}

      assert Overlay.check_request(snackbar.(action_label: "Undo", action_disabled: true), press) ==
               {:error, :disabled}

      assert Overlay.check_request(snackbar.(action_label: "Undo"), press) == :ok
      assert Overlay.check_request(snackbar.([]), %{press | event: :on_dismiss}) == :ok
    end

    test "action/2 finds the DialogAction by value" do
      dialog = dialog([], [Widget.new("DialogAction", id: "a1", label: "OK", value: "ok")])
      assert {:ok, %Widget{id: "a1"}} = Overlay.action(dialog, "ok")
      assert Overlay.action(dialog, "no") == :error
      assert Overlay.action(sheet([]), "ok") == :error
    end
  end

  describe "focus_target/2" do
    test "the opener of a modal that closed, when it is still shown" do
      before = page([button("open"), dialog(open: true)])
      assert Overlay.focus_target(before, page([button("open"), dialog([])])) == "open"
      assert Overlay.focus_target(before, page([button("open")])) == "open"
    end

    test "nil when the opener is missing or nothing closed" do
      before = page([button("open"), dialog(open: true)])
      assert Overlay.focus_target(before, page([dialog([])])) == nil
      assert Overlay.focus_target(before, before) == nil

      assert Overlay.focus_target(page([button("open"), dialog([])]), page([button("open")])) ==
               nil

      no_opener = page([Widget.new("Dialog", [id: "d", title: "T", open: true], [action("ok")])])
      assert Overlay.focus_target(no_opener, page([])) == nil
    end

    test "an opener inside a closed modal is not a target" do
      before = page([sheet([open: true], [button("open")]), dialog(open: true)])
      after_close = page([sheet([], [button("open")]), dialog([])])
      assert Overlay.focus_target(before, after_close) == nil
    end
  end

  describe "references/1" do
    test "openers and tooltip children; the first naming wins" do
      tree =
        page([
          tooltip([], button("open")),
          dialog(open: true),
          Widget.new("Dialog", [id: "d2", title: "Again", opener: "open"], [action("ok")]),
          Widget.new("Tooltip", [id: "t2", message: "Other"], [button("open")])
        ])

      assert Overlay.references(tree) == %{
               openers: %{"open" => %{overlay_id: "d", open: true}},
               tooltips: %{"open" => %{tooltip_id: "t", message: "Hint"}}
             }
    end
  end

  describe "__render_errors__/1" do
    test ":no_way_out and :stacked_modal on the tree a renderer shows" do
      trapped = dialog([dismissible: false], [action("ok", disabled: true)])
      assert [%{reason: :no_way_out, path: [0]}] = Overlay.__render_errors__(page([trapped]))

      stacked = page([dialog(open: true), sheet(open: true)])

      assert [%{reason: :stacked_modal, path: [1], first_path: [0]}] =
               Overlay.__render_errors__(stacked)

      assert Overlay.__render_errors__(page([dialog(open: true), sheet([])])) == []
    end
  end
end
