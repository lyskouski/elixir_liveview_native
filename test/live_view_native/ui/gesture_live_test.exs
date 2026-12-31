defmodule LiveViewNative.UI.GestureLiveTest do
  # A GestureDetector in a running App (docs/adr/R-034.md): server-side
  # delivery of every gesture event, the rejections, the test helpers, the
  # keymap and assert_accessible/1. The App and this test have no platform
  # check and no Web-only params: they use the widget tree, the
  # LiveViewNative.UI.Test helpers and render_hook/3 with the R-009 wire
  # format, `{lvn_widget, lvn_event}`, exactly as the LvnGesture hook sends.
  use ExUnit.Case, async: true
  use LiveViewNative.UI.Test

  import ExUnit.CaptureLog
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias LiveViewNative.UI.{Action, Event, TestRenderer, Widget, Widgets}
  alias LiveViewNativeTest.UI.GestureAppLive

  @endpoint LiveViewNativeTest.Endpoint

  # Event, handler and the helper that sends it.
  @gestures [
    {:on_tap, "open", &LiveViewNative.UI.Test.tap/2},
    {:on_double_tap, "like", &LiveViewNative.UI.Test.double_tap/2},
    {:on_long_press, "menu", &LiveViewNative.UI.Test.long_press/2},
    {:on_swipe_left, "archive", &__MODULE__.swipe_left/2},
    {:on_swipe_right, "pin", &__MODULE__.swipe_right/2},
    {:on_swipe_up, "refresh", &__MODULE__.swipe_up/2},
    {:on_swipe_down, "hide", &__MODULE__.swipe_down/2}
  ]

  def swipe_left(view, id), do: swipe(view, id, :left)
  def swipe_right(view, id), do: swipe(view, id, :right)
  def swipe_up(view, id), do: swipe(view, id, :up)
  def swipe_down(view, id), do: swipe(view, id, :down)

  setup do
    conn =
      build_conn()
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.put_req_header("accept", "text/html")

    {:ok, view, _html} = live_isolated(conn, GestureAppLive)
    send(view.pid, {:observe, self()})
    _ = render(view)
    {:ok, view: view}
  end

  defp wire(id, event, extra \\ %{}),
    do: Map.merge(%{"lvn_widget" => id, "lvn_event" => Atom.to_string(event)}, extra)

  defp hook(view, handler, params), do: capture_log(fn -> render_hook(view, handler, params) end)

  defp warnings(log), do: length(Regex.scan(~r/GestureAppLive ignored a widget event/, log))

  defp set(view, attrs) do
    send(view.pid, {:assign, attrs})
    _ = render(view)
    view
  end

  defp doc(view), do: view |> render() |> Floki.parse_document!()

  defp one(view, selector) do
    assert [node] = Floki.find(doc(view), selector), "expected one #{selector}"
    node
  end

  defp attr(node, name) do
    case Floki.attribute(node, name) do
      [value] -> value
      [] -> nil
    end
  end

  defp part_button(view, id, event),
    do: one(view, ~s(##{id} button[data-lvn-gesture="#{event}"]))

  describe "server-side events" do
    test "each gesture arrives through render_hook/3 with the hook's exact params", %{view: view} do
      for {event, handler, _helper} <- @gestures do
        render_hook(view, handler, wire("row", event))

        assert_receive {:lvn_event, ^handler,
                        %Event{
                          event: ^event,
                          widget_id: "row",
                          widget_type: "GestureDetector",
                          value: nil
                        }}
      end
    end

    test "each gesture arrives through its test helper", %{view: view} do
      for {event, handler, helper} <- @gestures do
        assert %Phoenix.LiveViewTest.View{} = helper.(view, "row")

        assert_receive {:lvn_event, ^handler,
                        %Event{
                          event: ^event,
                          widget_id: "row",
                          widget_type: "GestureDetector",
                          value: nil
                        }}
      end
    end

    test "a hotkey message equals the click for the surface and for a part button", %{view: view} do
      render_hook(view, "open", wire("row", :on_tap, %{"lvn_hotkey" => "Alt+O"}))
      assert_receive {:lvn_event, "open", %Event{event: :on_tap, widget_id: "row"}}

      render_hook(view, "like", wire("row", :on_double_tap, %{"lvn_hotkey" => "Alt+L"}))
      assert_receive {:lvn_event, "like", %Event{event: :on_double_tap, widget_id: "row"}}

      # The hotkey of another action is not this button's hotkey.
      log = hook(view, "like", wire("row", :on_double_tap, %{"lvn_hotkey" => "Alt+M"}))
      assert warnings(log) == 1
      refute_received {:lvn_event, _, _}
    end
  end

  describe "rejections" do
    test ":unbound_event for a gesture the detector does not bind", %{view: view} do
      for event <- [:on_tap, :on_double_tap, :on_swipe_right] do
        log = hook(view, "archive", wire("plain", event))
        assert warnings(log) == 1
        assert log =~ ":unbound_event"
      end

      refute_received {:lvn_event, _, _}
    end

    test ":disabled for every gesture of a disabled detector", %{view: view} do
      set(view, disabled: true)

      for {event, handler, _helper} <- @gestures do
        log = hook(view, handler, wire("row", event))
        assert log =~ ":disabled", Atom.to_string(event)
      end

      refute_received {:lvn_event, _, _}
    end

    test ":disabled for one gesture whose <g>_disabled is true; the others still work", %{
      view: view
    } do
      set(view, swipe_left_disabled: true)

      log = hook(view, "archive", wire("row", :on_swipe_left))
      assert log =~ ":disabled"
      refute_received {:lvn_event, _, _}

      render_hook(view, "pin", wire("row", :on_swipe_right))
      assert_receive {:lvn_event, "pin", %Event{event: :on_swipe_right}}
    end

    test ":unknown_widget for a wrong id", %{view: view} do
      log = hook(view, "open", wire("nope", :on_tap))
      assert log =~ ":unknown_widget"
      refute_received {:lvn_event, _, _}
    end

    test ":inert while a modal Dialog is open and the detector is outside it", %{view: view} do
      set(view, modal: true)

      for {event, handler, _helper} <- @gestures do
        log = hook(view, handler, wire("row", event))
        assert log =~ ":inert", Atom.to_string(event)
      end

      refute_received {:lvn_event, _, _}
    end

    test ":inert inside a hidden AnimatedOpacity, the equivalent of :closed", %{view: view} do
      render_hook(view, "menu", wire("faded", :on_long_press))
      assert_receive {:lvn_event, "menu", %Event{widget_id: "faded"}}

      set(view, opacity: 0)

      for {event, handler} <- [on_tap: "open", on_long_press: "menu"] do
        log = hook(view, handler, wire("faded", event))
        assert log =~ ":inert"
      end

      refute_received {:lvn_event, _, _}
    end
  end

  describe "test helpers" do
    test "fail without sending for an unbound gesture", %{view: view} do
      assert_raise ExUnit.AssertionError, ~r/no bound on_double_tap/, fn ->
        double_tap(view, "plain")
      end

      assert_raise ExUnit.AssertionError, ~r/no bound on_long_press/, fn ->
        long_press(view, "plain")
      end

      assert_raise ExUnit.AssertionError, ~r/no bound on_swipe_up/, fn ->
        swipe(view, "plain", :up)
      end

      assert_raise ExUnit.AssertionError, ~r/no bound on_tap/, fn -> tap(view, "plain") end

      # A widget with no such part button at all.
      assert_raise ExUnit.AssertionError, ~r/has no swipe left button/, fn ->
        swipe(view, "open-dialog", :left)
      end

      refute_received {:lvn_event, _, _}
    end

    test "fail without sending for a disabled detector or gesture", %{view: view} do
      set(view, disabled: true)

      for {_event, _handler, helper} <- @gestures do
        assert_raise ExUnit.AssertionError, ~r/disabled/, fn -> helper.(view, "row") end
      end

      set(view, disabled: false, swipe_left_disabled: true)

      assert_raise ExUnit.AssertionError, ~r/swipe left button .* is disabled/, fn ->
        swipe(view, "row", :left)
      end

      refute_received {:lvn_event, _, _}

      swipe(view, "row", :right)
      assert_receive {:lvn_event, "pin", _}
    end

    test "fail without sending for a hidden gesture or one behind a modal", %{view: view} do
      set(view, opacity: 0)

      assert_raise ExUnit.AssertionError, ~r/hidden from assistive technology/, fn ->
        long_press(view, "faded")
      end

      assert_raise ExUnit.AssertionError, ~r/hidden from assistive technology/, fn ->
        tap(view, "faded")
      end

      set(view, opacity: 1, modal: true)

      assert_raise ExUnit.AssertionError, ~r/behind an open Dialog/, fn ->
        double_tap(view, "row")
      end

      refute_received {:lvn_event, _, _}
    end

    test "swipe/3 raises ArgumentError for any other direction, before anything else", %{
      view: view
    } do
      for direction <- [:diagonal, "left", nil] do
        assert_raise ArgumentError, ~r/direction must be :left, :right, :up or :down/, fn ->
          swipe(view, "row", direction)
        end

        # Even for an unknown widget, the direction is checked first.
        assert_raise ArgumentError, fn -> swipe(view, "nope", direction) end
      end

      refute_received {:lvn_event, _, _}
    end
  end

  describe "keymap (2.1.4)" do
    test "the surface and every part button show their hotkey", %{view: view} do
      surface = one(view, "#row .lvn-gesture-detector__surface")
      assert attr(surface, "aria-keyshortcuts") == "Alt+O"
      assert [kbd] = Floki.find(surface, "kbd.lvn-hotkey")
      assert attr(kbd, "aria-hidden") == "true"

      for {event, key} <- [
            on_double_tap: "Alt+L",
            on_long_press: "Alt+M",
            on_swipe_left: "Alt+A",
            on_swipe_right: "Alt+P",
            on_swipe_up: "Alt+R",
            on_swipe_down: "Alt+H"
          ] do
        button = part_button(view, "row", event)
        assert attr(button, "aria-keyshortcuts") == key
        assert [kbd] = Floki.find(button, "kbd.lvn-hotkey")
        assert attr(kbd, "aria-hidden") == "true"
        assert Floki.text(kbd) == key
      end
    end

    test "remapping changes the shortcut and turning it off removes it", %{view: view} do
      send(view.pid, {:remap, :like, "Alt+K"})
      assert attr(part_button(view, "row", :on_double_tap), "aria-keyshortcuts") == "Alt+K"

      log = hook(view, "like", wire("row", :on_double_tap, %{"lvn_hotkey" => "Alt+L"}))
      assert warnings(log) == 1

      render_hook(view, "like", wire("row", :on_double_tap, %{"lvn_hotkey" => "Alt+K"}))
      assert_receive {:lvn_event, "like", %Event{event: :on_double_tap}}

      send(view.pid, {:disable_hotkey, :like})
      button = part_button(view, "row", :on_double_tap)
      assert attr(button, "aria-keyshortcuts") == nil
      assert Floki.find(button, "kbd") == []
      # The button itself still works.
      assert attr(button, "disabled") == nil
    end

    test "a single-character hotkey is turned off by Keymap.disable_single_character/1", %{
      view: view
    } do
      send(view.pid, {:remap, :archive, "A"})
      assert attr(part_button(view, "row", :on_swipe_left), "aria-keyshortcuts") == "A"

      send(view.pid, :disable_single_character)
      assert attr(part_button(view, "row", :on_swipe_left), "aria-keyshortcuts") == nil

      log = hook(view, "archive", wire("row", :on_swipe_left, %{"lvn_hotkey" => "A"}))
      assert warnings(log) == 1
      refute_received {:lvn_event, _, _}
    end

    test "a disabled double_tap_action disables only the double tap button", %{view: view} do
      send(view.pid, {:disable_action, :like})

      assert attr(part_button(view, "row", :on_double_tap), "disabled") != nil
      assert attr(part_button(view, "row", :on_double_tap), "phx-click") == nil
      assert attr(part_button(view, "row", :on_swipe_left), "disabled") == nil
      refute attr(one(view, "#row"), "data-lvn-gestures") =~ "on_double_tap"

      assert_raise ExUnit.AssertionError, ~r/disabled/, fn -> double_tap(view, "row") end
      log = hook(view, "like", wire("row", :on_double_tap))
      assert log =~ ":disabled"

      tap(view, "row")
      assert_receive {:lvn_event, "open", %Event{event: :on_tap}}
      assert_accessible(view)
    end

    test "a disabled action disables the whole detector, as for a Chip", %{view: view} do
      send(view.pid, {:disable_action, :open})
      surface = one(view, "#row .lvn-gesture-detector__surface")
      assert attr(surface, "aria-disabled") == "true"
      assert attr(surface, "tabindex") == nil
      assert attr(part_button(view, "row", :on_swipe_up), "disabled") != nil
    end

    test "two gestures on one hotkey are a :hotkey_conflict", %{view: view} do
      assert accessibility_problems(view) == []

      # Keymap.remap/4 refuses a conflict, so the keymap is built by hand,
      # as a keymap loaded from user settings could be.
      keymap = GestureAppLive.default_keymap()
      pin = Action.new!(id: :pin, label: "Pin", hotkeys: %{web: "Alt+A"})
      set(view, keymap: %{keymap | actions: Map.put(keymap.actions, :pin, pin)})

      assert [%{reason: :hotkey_conflict, message: message}] = accessibility_problems(view)
      assert message =~ "Alt+A"
      assert message =~ ":archive"
      assert message =~ ":pin"
    end

    test "two gestures naming one action are a :hotkey_conflict" do
      tree =
        Widget.new(
          "GestureDetector",
          [
            id: "row",
            label: "Message",
            swipe_left_label: "Archive",
            swipe_left_action: "archive",
            swipe_right_label: "Archive too",
            swipe_right_action: "archive",
            events: [on_swipe_left: "a", on_swipe_right: "b"]
          ],
          [Widget.new("Text", [], ["Hi"])]
        )

      {:ok, state} = TestRenderer.render(tree, defs: Widgets.core())

      assert [%{reason: :hotkey_conflict, message: message}] =
               accessibility_problems(state, keymap: GestureAppLive.default_keymap())

      assert message =~ ~s(action "archive" is named by 2 widgets)
    end
  end

  describe "assert_accessible/1" do
    test "passes in the enabled, disabled, partly disabled and modal-open states", %{view: view} do
      assert_accessible(view)
      assert accessibility_problems(view) == []

      set(view, disabled: true)
      assert_accessible(view)

      set(view, disabled: false, swipe_left_disabled: true)
      assert_accessible(view)

      set(view, swipe_left_disabled: false, modal: true)
      assert_accessible(view)

      set(view, modal: false, opacity: 0)
      assert_accessible(view)
    end

    test "a detector with all seven events reports no :pointer_only", %{view: view} do
      reasons = view |> accessibility_problems() |> Enum.map(& &1.reason)
      refute :pointer_only in reasons
      refute :missing_role in reasons
    end
  end

  describe "single code base" do
    test "the fixture and this test hold no platform check and no Web-only param" do
      for file <- [
            "test/support/live/ui_gesture_live.ex",
            "test/live_view_native/ui/gesture_live_test.exs"
          ] do
        source = File.read!(file)
        # The patterns are split so that this test does not match itself.
        for word <- ["plat" <> "form:", ":we" <> "b ->", "user_" <> "agent", "\"phx-" <> "value"] do
          refute source =~ word, "#{file} contains #{word}"
        end
      end
    end
  end
end
