defmodule LiveViewNative.UI.OverlayLiveTest do
  # The overlay widgets in a running app (docs/adr/R-031.md): the App
  # `LiveViewNativeTest.UI.OverlayAppLive` at /ui/overlays and the same page
  # as a screen of `LiveViewNativeTest.UI.OverlayHostLive` at
  # /ui/overlays/screen. See `LiveViewNativeTest.UI.OverlayScreens`.
  use ExUnit.Case, async: true
  use LiveViewNative.UI.Test

  import ExUnit.CaptureLog
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias LiveViewNative.UI.{Event, Overlay, ScreenHost, TestRenderer, Widgets}
  alias LiveViewNativeTest.UI.OverlayScreens

  @endpoint LiveViewNativeTest.Endpoint

  defp conn do
    build_conn()
    |> Plug.Test.init_test_session(%{})
    |> Plug.Conn.put_req_header("accept", "text/html")
    |> Phoenix.Controller.put_root_layout(html: {LiveViewNativeTest.UI.Layouts, :root})
  end

  defp app do
    {:ok, view, _html} = live(conn(), "/ui/overlays")
    send(view.pid, {:observe, self()})
    _ = render(view)
    view
  end

  defp screen_view do
    {:ok, view, _html} = live(conn(), "/ui/overlays/screen")
    view
  end

  # Helpers

  defp assigns(view), do: :sys.get_state(view.pid).socket.assigns

  # The overlay state of the page, in the App or in the hosted screen.
  defp state(view) do
    assigns = assigns(view)

    source =
      if Map.has_key?(assigns, :confirm_open) do
        assigns
      else
        assigns
        |> ScreenHost.manager()
        |> Map.fetch!(:screens)
        |> Map.fetch!(:overlays)
        |> Map.fetch!(:assigns)
      end

    Map.take(source, Keyword.keys(OverlayScreens.initial()))
  end

  defp doc(view) do
    {:ok, doc} = Floki.parse_document(render(view))
    doc
  end

  defp all(view, selector), do: Floki.find(doc(view), selector)

  defp one(view, selector) do
    assert [node] = all(view, selector), "expected one #{selector}"
    node
  end

  defp attr(node, name) do
    case Floki.attribute(node, name) do
      [value] -> value
      [] -> nil
    end
  end

  # The warnings of the two overlay hosts. `capture_log/1` also sees the
  # logs of other test modules that run at the same time, so they are left
  # out.
  defp warnings(log),
    do: length(Regex.scan(~r/Overlay(App|Host)Live ignored a widget event/, log))

  # The overlay hosts' warning lines, without LiveView's debug log of the
  # params.
  defp warning(log) do
    log
    |> String.split("\n")
    |> Enum.filter(&(&1 =~ "[warning]" and &1 =~ ~r/Overlay(App|Host)Live/))
    |> Enum.join("\n")
  end

  defp hook(view, handler, params) do
    capture_log(fn -> render_hook(view, handler, params) end)
  end

  defp result(value, extra \\ %{}) do
    Map.merge(
      %{"lvn_widget" => "confirm", "lvn_event" => "on_result", "value" => value},
      extra
    )
  end

  defp open_confirm(view) do
    tap(view, "delete")
    assert_receive {:lvn_event, "ask", _event}
    view
  end

  defp set(view, attrs) do
    send(view.pid, {:assign, attrs})
    _ = render(view)
    view
  end

  describe "on mount" do
    test "no modal is rendered, the openers are collapsed and the status region is empty" do
      view = app()

      assert all(view, "#confirm") == []
      assert all(view, "#options") == []
      assert all(view, "dialog") == []

      delete = one(view, "#delete")
      assert attr(delete, "aria-haspopup") == "dialog"
      assert attr(delete, "aria-expanded") == "false"
      assert attr(delete, "aria-controls") == nil

      saved = one(view, "#saved")
      assert attr(saved, "role") == "status"
      assert Floki.text(saved) == ""

      assert_widget(view, id: "delete", state: [expanded: false])
      assert_widget(view, id: "saved", role: :status, name: nil)
      assert_accessible(view)
    end

    test "the automatic tooltip describes its child and is hidden" do
      view = app()

      assert attr(one(view, "#delete"), "aria-describedby") == "del-tip-text"
      bubble = one(view, "#del-tip-text")
      assert attr(bubble, "role") == "tooltip"
      assert attr(bubble, "hidden") != nil
      assert Floki.text(bubble) == "Removes the file for good"
      assert attr(one(view, "#del-tip"), "data-lvn-mode") == "auto"

      assert_widget(view, id: "delete", name: "Delete", description: "Removes the file for good")
    end
  end

  describe "Dialog" do
    test "tap/2 on the opener opens the modal dialog, labelled by its title" do
      view = open_confirm(app())

      dialog = one(view, "dialog#confirm")
      assert attr(dialog, "open") != nil
      assert attr(dialog, "aria-modal") == "true"
      assert attr(dialog, "aria-labelledby") == "confirm-title"
      assert attr(dialog, "phx-hook") == "LvnDialog"
      assert attr(dialog, "data-lvn-opener") == "delete"
      assert view |> one("h2#confirm-title") |> Floki.text() == "Delete file?"

      delete = one(view, "#delete")
      assert attr(delete, "aria-expanded") == "true"
      assert attr(delete, "aria-controls") == "confirm"

      # The opener is behind the modal now, so assistive technology does
      # not reach it until the dialog closes; it keeps its state.
      assert_widget(view, id: "delete", state: [expanded: true])

      assert %{hidden: true, state: %{expanded: true}} =
               view
               |> renderer()
               |> TestRenderer.accessibility()
               |> Enum.find(&(&1.id == "delete"))

      # The icon of the icon-only opener is decorative.
      assert [_ | _] = all(view, ~s(#delete [aria-hidden="true"]))

      assert_widget(view, id: "confirm", role: :dialog, name: "Delete file?")
      assert_widget(view, id: "confirm-delete", role: :button, name: "Delete")
      assert_accessible(view)
    end

    test "respond/3 sends on_result with the value, and the server closes it" do
      view = open_confirm(app())

      respond(view, "confirm", "delete")

      assert_receive {:lvn_event, "answer",
                      %Event{event: :on_result, widget_id: "confirm", value: "delete"}}

      assert all(view, "#confirm") == []
      delete = one(view, "#delete")
      assert attr(delete, "aria-expanded") == "false"
      assert attr(delete, "aria-controls") == nil
      assert_widget(view, id: "last-result", text: "delete")
      assert_accessible(view)
    end

    test "dismiss/2 sends on_dismiss through the close button" do
      view = open_confirm(app())

      dismiss(view, "confirm")

      assert_receive {:lvn_event, "close_confirm",
                      %Event{event: :on_dismiss, widget_id: "confirm"}}

      assert all(view, "#confirm") == []
      assert_widget(view, id: "last-result", text: "dismissed")
    end

    test "server code alone opens the dialog and the sheet" do
      view = app()

      send(view.pid, {:assign, confirm_open: true})
      assert attr(one(view, "dialog#confirm"), "aria-modal") == "true"
      assert attr(one(view, "#delete"), "aria-expanded") == "true"
      assert_widget(view, id: "confirm", role: :dialog, name: "Delete file?")

      send(view.pid, {:assign, confirm_open: false, sheet_open: true})
      assert all(view, "#confirm") == []
      assert attr(one(view, "dialog#options"), "aria-modal") == "true"
      assert_widget(view, id: "options", role: :dialog, name: "Options")
      refute_received {:lvn_event, _, _}
    end

    test "a handle_info close removes the dialog and collapses the opener" do
      view = open_confirm(app())

      send(view.pid, :close_confirm)

      assert all(view, "#confirm") == []
      assert attr(one(view, "#delete"), "aria-expanded") == "false"
      assert attr(one(view, "#delete"), "aria-controls") == nil
    end

    test "while it is open, every widget outside it is hidden from assistive technology" do
      view = open_confirm(app())
      nodes = TestRenderer.accessibility(renderer(view))

      for id <- ["more", "delete", "last-result", "saved"] do
        assert %{hidden: true} = Enum.find(nodes, &(&1.id == id)), id
      end

      for id <- ["confirm", "confirm-cancel", "confirm-delete", "confirm-body"] do
        assert %{hidden: false} = Enum.find(nodes, &(&1.id == id)), id
      end
    end

    test "a dialog with dismissible: false has no close button and no scrim" do
      view = app() |> set(confirm_dismissible: false) |> open_confirm()

      assert all(view, "#confirm .lvn-dialog__close") == []
      assert all(view, "#confirm .lvn-dialog__scrim") == []
      assert attr(one(view, "#confirm"), "data-lvn-dismissible") == "false"
      assert_accessible(view)
    end
  end

  describe "BottomSheet" do
    test "it opens from its opener, always has a close button and dismisses" do
      view = app()
      tap(view, "more")

      sheet = one(view, "dialog#options")
      assert attr(sheet, "class") =~ "lvn-sheet"
      assert attr(sheet, "aria-modal") == "true"
      assert [_close] = all(view, "#options button.lvn-dialog__close")
      assert attr(one(view, "#more"), "aria-expanded") == "true"
      assert_widget(view, id: "options", role: :dialog, name: "Options")
      assert_accessible(view)

      dismiss(view, "options")
      assert_receive {:lvn_event, "close_sheet", %Event{event: :on_dismiss, widget_id: "options"}}
      assert all(view, "#options") == []
      assert attr(one(view, "#more"), "aria-expanded") == "false"
    end

    test "its content works while it is open" do
      view = app()
      tap(view, "more")
      tap(view, "rename")

      assert_receive {:lvn_event, "rename", %Event{event: :on_press, widget_id: "rename"}}
      assert all(view, "#options") == []
      assert_widget(view, id: "last-result", text: "rename")
    end
  end

  describe "Snackbar" do
    test "a handle_info fills the status region, which keeps its id" do
      view = app()
      assert one(view, "#saved")

      send(view.pid, :show_saved)

      saved = one(view, "#saved")
      assert attr(saved, "role") == "status"
      assert attr(saved, "data-lvn-duration") == "6000"
      assert saved |> Floki.find(".lvn-snackbar__message") |> Floki.text() == "Saved"
      assert_widget(view, id: "saved", role: :status, name: "Saved")
      assert_accessible(view)

      # Announced from the existing region: no focus move is asked for, and
      # its buttons stay in the Tab order.
      assert all(view, "[data-lvn-focus]") == []
      assert saved |> Floki.find("button[tabindex]") == []

      dismiss(view, "saved")

      assert_receive {:lvn_event, "close_snackbar",
                      %Event{event: :on_dismiss, widget_id: "saved"}}

      assert Floki.text(one(view, "#saved")) == ""
    end

    test "respond/2 presses its action, which has no timer" do
      view = open_confirm(app())
      respond(view, "confirm", "delete")

      saved = one(view, "#saved")
      assert attr(saved, "data-lvn-duration") == nil
      assert saved |> Floki.find("button.lvn-snackbar__action") |> Floki.text() =~ "Undo"
      assert_accessible(view)

      respond(view, "saved")
      assert_receive {:lvn_event, "undo", %Event{event: :on_action, widget_id: "saved"}}
      assert_widget(view, id: "last-result", text: "undone")
      assert Floki.text(one(view, "#saved")) == ""
    end
  end

  describe "server-mode Tooltip" do
    test "a handle_info shows it and dismiss/2 sends on_dismiss" do
      view = app()
      assert attr(one(view, "#hint-text"), "hidden") != nil
      assert attr(one(view, "#hint"), "data-lvn-mode") == "server"
      assert attr(one(view, "#hint"), "data-lvn-dismiss") == "hide_hint"

      send(view.pid, :show_hint)
      assert attr(one(view, "#hint-text"), "hidden") == nil
      assert attr(one(view, "#more"), "aria-describedby") == "hint-text"
      assert_accessible(view)

      dismiss(view, "hint")
      assert_receive {:lvn_event, "hide_hint", %Event{event: :on_dismiss, widget_id: "hint"}}
      assert attr(one(view, "#hint-text"), "hidden") != nil
    end
  end

  describe "rejected messages" do
    test ":closed — a result for a closed dialog" do
      view = app()
      before = state(view)

      log = hook(view, "answer", result("delete"))

      assert warnings(log) == 1
      assert log =~ ":closed"
      refute warning(log) =~ ~s("delete")
      assert state(view) == before
      refute_received {:lvn_event, _, _}
    end

    test ":inert — a press behind the open dialog" do
      view = open_confirm(app())
      before = state(view)

      log =
        hook(view, "more", %{"lvn_widget" => "more", "lvn_event" => "on_press", "value" => "x9"})

      assert warnings(log) == 1
      assert log =~ ":inert"
      refute warning(log) =~ "x9"
      assert state(view) == before
      refute_received {:lvn_event, _, _}
    end

    test ":invalid_value — a forged result" do
      view = open_confirm(app())
      before = state(view)

      log = hook(view, "answer", result("secret-forged"))

      assert warnings(log) == 1
      assert log =~ ":invalid_value"
      refute warning(log) =~ "secret-forged"
      assert state(view) == before
      refute_received {:lvn_event, _, _}
    end

    test ":disabled — the result of a disabled action" do
      view = app() |> set(delete_disabled: true) |> open_confirm()
      before = state(view)

      log = hook(view, "answer", result("delete"))

      assert warnings(log) == 1
      assert log =~ ":disabled"
      refute warning(log) =~ ~s("delete")
      assert state(view) == before
      refute_received {:lvn_event, _, _}
    end

    test ":unbound_event — dismissing a dialog that can't be dismissed" do
      view = app() |> set(confirm_dismissible: false) |> open_confirm()
      before = state(view)

      log =
        hook(view, "close_confirm", %{
          "lvn_widget" => "confirm",
          "lvn_event" => "on_dismiss",
          "value" => "v-77"
        })

      assert warnings(log) == 1
      assert log =~ ":unbound_event"
      refute warning(log) =~ "v-77"
      assert state(view) == before
      refute_received {:lvn_event, _, _}

      # Also when the dialog does not bind on_dismiss at all.
      set(view, confirm_binds_dismiss: false)
      before = state(view)

      log = hook(view, "close_confirm", %{"lvn_widget" => "confirm", "lvn_event" => "on_dismiss"})

      assert warnings(log) == 1
      assert warning(log) =~ ":unbound_event"
      assert state(view) == before
      refute_received {:lvn_event, _, _}
    end

    test ":unbound_event — the action of a snackbar without one" do
      view = app()
      send(view.pid, :show_saved)
      before = state(view)

      log = hook(view, "undo", %{"lvn_widget" => "saved", "lvn_event" => "on_action"})

      assert warnings(log) == 1
      assert log =~ ":unbound_event"
      assert state(view) == before
      refute_received {:lvn_event, _, _}
    end

    test ":closed — dismissing a closed snackbar or a hidden server tooltip" do
      view = app()
      before = state(view)

      for {handler, id} <- [{"close_snackbar", "saved"}, {"hide_hint", "hint"}] do
        log = hook(view, handler, %{"lvn_widget" => id, "lvn_event" => "on_dismiss"})
        assert warnings(log) == 1
        assert log =~ ":closed"
      end

      assert state(view) == before
    end

    test "the LiveView survives every rejection" do
      view = open_confirm(app())
      hook(view, "answer", result("nope"))
      assert Process.alive?(view.pid)
      respond(view, "confirm", "cancel")
      assert_receive {:lvn_event, "answer", %Event{value: "cancel"}}
    end
  end

  describe "hotkeys" do
    test "the action is shown with its hotkey" do
      view = open_confirm(app())

      button = one(view, "#confirm button[value=delete]")
      assert attr(button, "aria-keyshortcuts") == "Alt+D"
      assert button |> Floki.find("kbd.lvn-hotkey") |> Floki.text() =~ "D"
      assert attr(one(view, "#confirm button[value=cancel]"), "aria-keyshortcuts") == nil
    end

    test "Alt+D sends the same event as respond/3" do
      by_key = open_confirm(app())
      render_hook(by_key, "answer", result("delete", %{"lvn_hotkey" => "Alt+D"}))
      assert_receive {:lvn_event, "answer", key_event}

      by_helper = open_confirm(app())
      respond(by_helper, "confirm", "delete")
      assert_receive {:lvn_event, "answer", helper_event}

      assert key_event == helper_event
      assert state(by_key) == state(by_helper)
    end

    test "a remapped hotkey replaces the old one" do
      view = app()
      send(view.pid, {:remap, :confirm_delete, "Alt+X"})
      open_confirm(view)

      assert attr(one(view, "#confirm button[value=delete]"), "aria-keyshortcuts") == "Alt+X"

      log = hook(view, "answer", result("delete", %{"lvn_hotkey" => "Alt+D"}))
      assert warnings(log) == 1
      refute warning(log) =~ "Alt+D"
      refute_received {:lvn_event, _, _}

      render_hook(view, "answer", result("delete", %{"lvn_hotkey" => "Alt+X"}))
      assert_receive {:lvn_event, "answer", %Event{value: "delete"}}
    end

    test "a disabled hotkey is rejected and no longer shown" do
      view = app()
      send(view.pid, {:disable_hotkey, :confirm_delete})
      open_confirm(view)

      assert attr(one(view, "#confirm button[value=delete]"), "aria-keyshortcuts") == nil

      log = hook(view, "answer", result("delete", %{"lvn_hotkey" => "Alt+D"}))
      assert warnings(log) == 1
      refute_received {:lvn_event, _, _}
    end

    test "a hotkey claimed for the wrong action is rejected" do
      view = open_confirm(app())

      for params <- [
            result("cancel", %{"lvn_hotkey" => "Alt+D"}),
            result("delete", %{"lvn_hotkey" => "Alt+Z"})
          ] do
        log = hook(view, "answer", params)
        assert warnings(log) == 1
      end

      refute_received {:lvn_event, _, _}
      assert state(view).confirm_open
    end

    test "Keymap.disable_single_character/1 turns off a single-character remap" do
      view = app()
      send(view.pid, {:remap, :confirm_delete, "D"})
      open_confirm(view)
      assert attr(one(view, "#confirm button[value=delete]"), "aria-keyshortcuts") == "D"

      send(view.pid, :disable_single_character)
      assert attr(one(view, "#confirm button[value=delete]"), "aria-keyshortcuts") == nil

      log = hook(view, "answer", result("delete", %{"lvn_hotkey" => "D"}))
      assert warnings(log) == 1
      refute_received {:lvn_event, _, _}
    end

    test "a disabled action disables its dialog button and its snackbar button" do
      view = app()
      send(view.pid, {:set_enabled, :confirm_delete, false})
      open_confirm(view)

      assert attr(one(view, "#confirm button[value=delete]"), "disabled") != nil

      assert_raise ExUnit.AssertionError, ~r/disabled/, fn ->
        respond(view, "confirm", "delete")
      end

      log = hook(view, "answer", result("delete", %{"lvn_hotkey" => "Alt+D"}))
      assert log =~ ":disabled"

      respond(view, "confirm", "cancel")
      set(view, snackbar: :undo)
      send(view.pid, {:set_enabled, :undo, false})

      assert attr(one(view, "#saved button.lvn-snackbar__action"), "disabled") != nil
      assert_raise ExUnit.AssertionError, ~r/disabled/, fn -> respond(view, "saved") end

      log = hook(view, "undo", %{"lvn_widget" => "saved", "lvn_event" => "on_action"})
      assert log =~ ":disabled"
    end
  end

  describe "helper failures send nothing" do
    test "dismiss/2" do
      view = app()

      cases = [
        {"confirm", ~r/closed/},
        {"options", ~r/closed/},
        {"saved", ~r/closed/},
        {"hint", ~r/closed/},
        {"del-tip", ~r/automatic mode/},
        {"more", ~r/not a Dialog/},
        {"nobody", ~r/nobody/}
      ]

      for {id, message} <- cases do
        assert_raise ExUnit.AssertionError, message, fn -> dismiss(view, id) end
      end

      send(view.pid, :show_saved)
      open_confirm(view)

      assert_raise ExUnit.AssertionError, ~r/behind an open/, fn -> dismiss(view, "saved") end

      set(view, confirm_dismissible: false)

      assert_raise ExUnit.AssertionError, ~r/dismissible: false/, fn ->
        dismiss(view, "confirm")
      end

      set(view, confirm_binds_dismiss: false)

      assert_raise ExUnit.AssertionError, ~r/no bound on_dismiss/, fn ->
        dismiss(view, "confirm")
      end

      refute_received {:lvn_event, _, _}
    end

    test "respond/3" do
      view = app()

      assert_raise ExUnit.AssertionError, ~r/closed/, fn -> respond(view, "confirm", "delete") end

      assert_raise ExUnit.AssertionError, ~r/not a Dialog/, fn ->
        respond(view, "options", "x")
      end

      assert_raise ArgumentError, fn -> respond(view, "confirm", :delete) end

      set(view, delete_disabled: true)
      open_confirm(view)

      assert_raise ExUnit.AssertionError, ~r/no action with value "keep"/, fn ->
        respond(view, "confirm", "keep")
      end

      assert_raise ExUnit.AssertionError, ~r/disabled/, fn ->
        respond(view, "confirm", "delete")
      end

      refute_received {:lvn_event, _, _}
    end

    test "respond/2" do
      view = app()

      assert_raise ExUnit.AssertionError, ~r/closed/, fn -> respond(view, "saved") end
      assert_raise ExUnit.AssertionError, ~r/not a Snackbar/, fn -> respond(view, "confirm") end

      send(view.pid, :show_saved)

      assert_raise ExUnit.AssertionError, ~r/no :action_label/, fn -> respond(view, "saved") end

      set(view, snackbar: :undo, sheet_open: true)

      assert_raise ExUnit.AssertionError, ~r/behind an open/, fn -> respond(view, "saved") end

      refute_received {:lvn_event, _, _}
    end
  end

  describe "in a ScreenHost screen" do
    test "the same flows work and are accessible in every state" do
      view = screen_view()
      assert_accessible(view)
      assert all(view, "#confirm") == []

      tap(view, "delete")
      assert state(view).confirm_open
      assert attr(one(view, "dialog#confirm"), "aria-modal") == "true"
      assert attr(one(view, "#delete"), "aria-expanded") == "true"
      assert_accessible(view)

      respond(view, "confirm", "delete")
      assert all(view, "#confirm") == []
      assert state(view).last_result == "delete"
      assert state(view).snackbar == :undo
      assert_widget(view, id: "saved", role: :status, name: "File deleted")
      assert_accessible(view)

      respond(view, "saved")
      assert state(view).last_result == "undone"

      tap(view, "more")
      assert_accessible(view)
      dismiss(view, "options")
      refute state(view).sheet_open
    end

    test "the screen rejects a press behind the modal and takes the hotkey" do
      view = screen_view()
      tap(view, "delete")
      before = state(view)

      log = hook(view, "more", %{"lvn_widget" => "more", "lvn_event" => "on_press"})
      assert warnings(log) == 1
      assert log =~ ":inert"
      assert state(view) == before

      render_hook(view, "answer", result("delete", %{"lvn_hotkey" => "Alt+D"}))
      assert state(view).last_result == "delete"
      refute state(view).confirm_open
    end
  end

  describe "TestRenderer" do
    test "dismiss/2 and respond/2,3 need a running app" do
      assigns = Map.new(OverlayScreens.initial()) |> Map.put(:confirm_open, true)
      {:ok, state} = TestRenderer.render(OverlayScreens.tree(assigns), defs: Widgets.core())

      assert_raise ArgumentError, fn -> dismiss(state, "confirm") end
      assert_raise ArgumentError, fn -> respond(state, "confirm", "delete") end
      assert_raise ArgumentError, fn -> respond(state, "saved") end
    end

    test "open, result and dismiss on the same fixture trees, with no HTML" do
      apply = fn assigns, name, value ->
        Map.merge(assigns, Map.new(OverlayScreens.handle(name, value)))
      end

      render = &TestRenderer.render(OverlayScreens.tree(&1), defs: Widgets.core())

      closed = Map.new(OverlayScreens.initial())
      {:ok, state} = render.(closed)
      refute TestRenderer.find(state, "confirm") |> elem(1) |> Overlay.open?()
      assert_widget(state, id: "delete", state: [expanded: false])
      assert Overlay.check_event(state.tree, "confirm") == {:error, :closed}

      # Open: the press on the opener.
      assert Overlay.check_event(state.tree, "delete") == :ok
      opened = apply.(closed, "ask", nil)
      {:ok, state} = render.(opened)
      assert_widget(state, id: "confirm", role: :dialog, name: "Delete file?")
      assert_widget(state, id: "delete", state: [expanded: true])
      assert Overlay.check_event(state.tree, "more") == {:error, :inert}
      assert_accessible(state, keymap: OverlayScreens.default_keymap())

      # Result: "delete" is allowed, a forged value is not.
      {:ok, dialog} = TestRenderer.find(state, "confirm")
      assert Overlay.check_result(dialog, "delete") == :ok
      assert Overlay.check_result(dialog, "forged") == {:error, :invalid_value}

      answered = apply.(opened, "answer", "delete")
      {:ok, state} = render.(answered)
      refute Enum.any?(TestRenderer.accessibility(state), &(&1.id == "confirm"))
      assert_widget(state, id: "last-result", text: "delete")
      assert_widget(state, id: "saved", role: :status, name: "File deleted")
      assert_widget(state, id: "delete", state: [expanded: false])

      assert Overlay.focus_target(OverlayScreens.tree(opened), state.tree) ==
               "delete"

      # Dismiss: the snackbar empties its region.
      dismissed = apply.(answered, "close_snackbar", nil)
      {:ok, state} = render.(dismissed)
      assert_widget(state, id: "saved", role: :status, name: nil)
      assert_accessible(state, keymap: OverlayScreens.default_keymap())
    end

    test "renders the same page in every state without accessibility problems" do
      base = Map.new(OverlayScreens.initial())

      states = [
        base,
        %{base | confirm_open: true},
        %{base | sheet_open: true},
        %{base | snackbar: :saved},
        %{base | snackbar: :undo},
        %{base | hint_open: true}
      ]

      for assigns <- states do
        {:ok, state} = TestRenderer.render(OverlayScreens.tree(assigns), defs: Widgets.core())
        assert_accessible(state, keymap: OverlayScreens.default_keymap())
      end
    end
  end

  defp renderer(view) do
    {:ok, state} =
      view
      |> assigns()
      |> OverlayScreens.tree()
      |> TestRenderer.render(defs: Widgets.core())

    state
  end
end
