defmodule LiveViewNative.Examples.ScreensTest do
  # Tests the LiveView and screens of examples/screens (R-019,
  # docs/adr/R-019.md). Only `examples/screens/lib/screens_web/live` is
  # compiled into the library's test build; `ScreensWeb.ScreensLive` is
  # served by the shared test endpoint at /screens and /screens/:screen.
  use ExUnit.Case, async: true
  use LiveViewNative.UI.Test

  import ExUnit.CaptureLog
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias LiveViewNative.UI.{Event, Screen, ScreenHost, ScreenManager}
  alias LiveViewNative.UI.Action.{Hotkey, Keymap}
  alias ScreensWeb.Notes

  @endpoint LiveViewNativeTest.Endpoint
  @base "/screens"

  setup do
    conn =
      build_conn()
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.put_req_header("accept", "text/html")

    {:ok, conn: conn}
  end

  # Helpers

  defp mount_view(conn, path \\ @base) do
    {:ok, view, _html} = live(conn, path)
    view
  end

  defp note(id), do: Notes.get(id)

  defp manager(view), do: ScreenHost.manager(:sys.get_state(view.pid).socket.assigns)
  defp screen_name(view), do: ScreenManager.current(manager(view)).name

  defp app_node(html) do
    {:ok, doc} = Floki.parse_document(html)
    assert [node] = Floki.find(doc, "div.lvn-app")
    node
  end

  defp screen_node(html) do
    assert [node] = html |> app_node() |> Floki.find("#lvn-screen")
    node
  end

  defp attr(node, name) do
    case Floki.attribute(node, name) do
      [value] -> value
      [] -> nil
    end
  end

  defp screen_attr(view, name), do: view |> render() |> screen_node() |> attr(name)
  defp nav(view), do: view |> screen_attr("data-lvn-nav") |> String.to_integer()

  defp announcer(view) do
    assert [node] = view |> render() |> app_node() |> Floki.find("#lvn-announcer")
    node
  end

  defp announced(view), do: view |> announcer() |> Floki.text() |> String.trim()

  # The ids inside #lvn-screen in document order.
  defp ids(view) do
    view
    |> render()
    |> screen_node()
    |> Floki.children()
    |> Floki.find("[id]")
    |> Enum.flat_map(&Floki.attribute(&1, "id"))
  end

  defp button(view, id) do
    assert [{"button", attrs, _} = node] = view |> render() |> app_node() |> Floki.find("##{id}")
    {attrs, node}
  end

  defp hotkey_params(widget, hotkey) do
    %{"lvn_widget" => widget, "lvn_event" => "on_press", "lvn_hotkey" => hotkey}
  end

  # The handler each hotkey button sends, as the LvnHotkeys hook does.
  @handlers %{"log-in" => "log_in", "log-out" => "log_out", "back" => "back"}

  defp press(view, widget, hotkey) do
    render_hook(view, Map.fetch!(@handlers, widget), hotkey_params(widget, hotkey))
    view
  end

  defp assert_notes_screen(view) do
    assert_widget(view, id: "notes-title", text: "Notes")

    for id <- 1..3 do
      assert_widget(view, id: "note-#{id}", role: :button, name: note(id).title)
    end

    view
  end

  defp assert_note_screen(view, id) do
    assert_widget(view, id: "note-heading", text: note(id).title)
    assert_widget(view, id: "note-body", text: note(id).body)
    view
  end

  defp title_of(conn, path) do
    body =
      conn
      |> Phoenix.Controller.put_root_layout(html: {LiveViewNativeTest.UI.Layouts, :root})
      |> get(path)
      |> html_response(200)

    assert [title] = body |> Floki.parse_document!() |> Floki.find("title")
    Floki.text(title)
  end

  describe "flow" do
    test "/screens shows the login screen", %{conn: conn} do
      view = mount_view(conn)
      assert_widget(view, id: "login-title", text: "Log in")
      assert screen_name(view) == :login
    end

    test "log in shows the notes screen with every note", %{conn: conn} do
      conn |> mount_view() |> tap("log-in") |> assert_notes_screen()
    end

    test "log in is a switch: login is not in the history and the notes screen has no back",
         %{conn: conn} do
      view = conn |> mount_view() |> tap("log-in")
      assert ScreenManager.history(manager(view)) == []
      refute "back" in ids(view)
    end

    test "log in on the screens alone leaves an empty history" do
      manager =
        Enum.reduce(
          [ScreensWeb.Screens.Login, ScreensWeb.Screens.Notes, ScreensWeb.Screens.Note],
          ScreenManager.new(),
          fn module, manager ->
            {:ok, screen} = Screen.new(module)
            ScreenManager.add(manager, screen)
          end
        )

      event = %Event{event: :on_press, widget_id: "log-in", widget_type: "Button"}
      {:ok, manager} = ScreenManager.dispatch_event(manager, "log_in", event)

      assert ScreenManager.current(manager).name == :notes
      assert ScreenManager.history(manager) == []
    end

    test "a note button shows that note, and back shows the list again", %{conn: conn} do
      view = conn |> mount_view() |> tap("log-in") |> tap("note-2")
      assert_note_screen(view, 2)

      view |> tap("back") |> assert_notes_screen()
    end

    test "the retained note screen shows the newly opened note", %{conn: conn} do
      view = conn |> mount_view() |> tap("log-in") |> tap("note-1")
      assert_note_screen(view, 1)

      view |> tap("back") |> tap("note-3") |> assert_note_screen(3)
    end

    test "log out shows the login screen again", %{conn: conn} do
      view = conn |> mount_view() |> tap("log-in") |> tap("log-out")
      assert_widget(view, id: "login-title", text: "Log in")
    end

    test "the whole flow, with the URL at every step", %{conn: conn} do
      view = mount_view(conn)
      assert_widget(view, id: "login-title", text: "Log in")

      tap(view, "log-in")
      assert_patch(view, "/screens/notes")
      assert_notes_screen(view)

      tap(view, "note-2")
      assert_patch(view, "/screens/note")
      assert_note_screen(view, 2)

      tap(view, "back")
      assert_patch(view, "/screens/notes")
      assert_notes_screen(view)

      tap(view, "log-out")
      assert_patch(view, "/screens")
      assert_widget(view, id: "login-title", text: "Log in")
    end

    test "browser back from a note shows the list, as in-app back does", %{conn: conn} do
      view = conn |> mount_view() |> tap("log-in") |> tap("note-2")
      render_patch(view, "/screens/notes")

      assert screen_name(view) == :notes
      assert_notes_screen(view)
      assert screen_attr(view, "data-lvn-focus") == "note-2"
    end

    test "a deep link to /screens/note shows the empty state", %{conn: conn} do
      view = mount_view(conn, "/screens/note")
      assert_widget(view, id: "no-note", text: "No note selected")
      refute "back" in ids(view)

      view |> tap("all-notes") |> assert_notes_screen()
      assert_patch(view, "/screens/notes")
    end

    test "an unknown URL shows the login screen and does not crash", %{conn: conn} do
      assert {:error, {kind, %{to: "/screens"}}} = result = live(conn, "/screens/nope")
      assert kind in [:live_redirect, :redirect]

      {:ok, view, _html} = follow_redirect(result, conn)
      assert_widget(view, id: "login-title", text: "Log in")

      view |> tap("log-in") |> render_patch("/screens/nope")
      assert Process.alive?(view.pid)
      assert_widget(view, id: "login-title", text: "Log in")
    end

    test "hotkeys navigate exactly as the taps do", %{conn: conn} do
      by_tap = conn |> mount_view() |> tap("log-in") |> tap("note-2") |> tap("back")

      by_hotkey =
        conn
        |> mount_view()
        |> press("log-in", "Alt+Shift+L")
        |> tap("note-2")
        |> press("back", "Alt+Shift+ArrowLeft")

      assert screen_name(by_hotkey) == :notes
      assert ScreenManager.history(manager(by_hotkey)) == ScreenManager.history(manager(by_tap))

      for name <- ["data-lvn-nav", "data-lvn-focus", "data-lvn-screen", "class"] do
        assert screen_attr(by_hotkey, name) == screen_attr(by_tap, name), name
      end

      press(by_hotkey, "log-out", "Alt+Shift+O")
      assert_widget(by_hotkey, id: "login-title", text: "Log in")
    end

    test "the example's live directory has no platform code" do
      dir = Path.expand("../../../examples/screens/lib/screens_web/live", __DIR__)
      files = Path.wildcard(Path.join(dir, "**/*.ex"))
      assert length(files) == 5

      for file <- files,
          {line, number} <- Enum.with_index(File.read!(file) |> String.split("\n"), 1) do
        refute line =~ ~r/Target|:web|:ios|:android|:macos|:windows|:linux/,
               "#{file}:#{number}: #{line}"
      end
    end
  end

  describe "web rendering" do
    test "on mount there is no transition and data-lvn-nav is 0", %{conn: conn} do
      view = mount_view(conn)
      refute screen_attr(view, "class") =~ "lvn-transition"
      assert screen_attr(view, "data-lvn-nav") == "0"
      assert screen_attr(view, "style") == nil
    end

    test "opening a note slides left for 300 ms, and back slides right", %{conn: conn} do
      view = conn |> mount_view() |> tap("log-in") |> tap("note-1")

      assert screen_attr(view, "class") ==
               "lvn-screen lvn-transition lvn-transition--slide-left"

      assert screen_attr(view, "style") == "--lvn-transition-duration:300ms"

      tap(view, "back")

      assert screen_attr(view, "class") ==
               "lvn-screen lvn-transition lvn-transition--slide-right"

      assert screen_attr(view, "style") == "--lvn-transition-duration:300ms"
    end
  end

  describe "accessibility" do
    test "role, name and state of every control and text (1.3.1, 4.1.2)", %{conn: conn} do
      view = mount_view(conn)

      assert_widget(view,
        id: "log-in",
        role: :button,
        name: "Log in as demo user",
        state: [disabled: false]
      )

      tap(view, "log-in")
      assert_widget(view, id: "log-out", role: :button, name: "Log out", state: [disabled: false])

      for id <- 1..3 do
        assert_widget(view,
          id: "note-#{id}",
          role: :button,
          name: note(id).title,
          state: [disabled: false]
        )
      end

      tap(view, "note-2")
      assert_widget(view, id: "back", role: :button, name: "Back", state: [disabled: false])
      assert_widget(view, id: "note-heading", role: :text, name: note(2).title)
      assert_widget(view, id: "note-body", role: :text, name: note(2).body)

      deep = mount_view(conn, "/screens/note")

      assert_widget(deep,
        id: "all-notes",
        role: :button,
        name: "All notes",
        state: [disabled: false]
      )

      assert_widget(deep, id: "no-note", role: :text, name: "No note selected")
    end

    test "every screen of the flow passes assert_accessible", %{conn: conn} do
      conn
      |> mount_view()
      |> assert_accessible()
      |> tap("log-in")
      |> assert_accessible()
      |> tap("note-2")
      |> assert_accessible()
      |> tap("back")
      |> assert_accessible()
      |> tap("log-out")
      |> assert_accessible()

      conn |> mount_view("/screens/note") |> assert_accessible()
    end

    test "native buttons, and the only tabindex is -1 on #lvn-screen (2.1.1, 2.1.2)",
         %{conn: conn} do
      check = fn view ->
        html = render(view)

        for {_, attrs, _} <- html |> app_node() |> Floki.find("button") do
          assert {"type", "button"} in attrs
        end

        assert [{"div", attrs, _}] = html |> app_node() |> Floki.find("[tabindex]")
        assert {"id", "lvn-screen"} in attrs
        assert {"tabindex", "-1"} in attrs
      end

      view = mount_view(conn)
      check.(view)
      view |> tap("log-in") |> check.()
      view |> tap("note-1") |> check.()
      conn |> mount_view("/screens/note") |> check.()
    end

    test "focus order follows the reading order (2.4.3)", %{conn: conn} do
      view = conn |> mount_view() |> tap("log-in")
      assert ids(view) == ["notes-title", "note-1", "note-2", "note-3", "log-out"]

      tap(view, "note-2")
      assert ids(view) == ["note-heading", "note-body", "back"]
    end

    test "back by tap returns focus to the opened note button (2.4.3)", %{conn: conn} do
      view = mount_view(conn)
      assert nav(view) == 0

      tap(view, "log-in")
      assert nav(view) == 1

      tap(view, "note-2")
      assert nav(view) == 2
      assert screen_attr(view, "data-lvn-focus") == nil

      tap(view, "back")
      assert nav(view) == 3
      assert screen_attr(view, "data-lvn-focus") == "note-2"
    end

    test "back by hotkey returns focus to the opened note button (2.4.3)", %{conn: conn} do
      view = conn |> mount_view() |> press("log-in", "Alt+Shift+L") |> tap("note-2")
      assert nav(view) == 2

      press(view, "back", "Alt+Shift+ArrowLeft")
      assert nav(view) == 3
      assert screen_attr(view, "data-lvn-focus") == "note-2"
    end

    test "the live region announces every step (4.1.3)", %{conn: conn} do
      view = mount_view(conn)
      region = announcer(view)
      assert attr(region, "role") == "status"
      assert attr(region, "aria-live") == "polite"
      assert announced(view) == ""

      for {widget, title} <- [
            {"log-in", "Notes"},
            {"note-2", "Note"},
            {"back", "Notes"},
            {"log-out", "Log in"}
          ] do
        tap(view, widget)
        assert announced(view) == title
      end
    end

    test "the page title names the screen of every URL (2.4.2)", %{conn: conn} do
      assert title_of(conn, "/screens") =~ "Log in"
      assert title_of(conn, "/screens/notes") =~ "Notes"
      assert title_of(conn, "/screens/note") =~ "Note"
      refute title_of(conn, "/screens/note") =~ "Notes"
    end

    test "hotkeys are shown and exposed, each with a modifier (2.1.4)", %{conn: conn} do
      check = fn view, id, aria ->
        {attrs, node} = button(view, id)
        assert {"aria-keyshortcuts", aria} in attrs
        assert [{"kbd", kbd_attrs, _}] = Floki.find(node, "kbd.lvn-hotkey")
        assert {"aria-hidden", "true"} in kbd_attrs
      end

      view = mount_view(conn)
      check.(view, "log-in", "Alt+Shift+L")
      tap(view, "log-in")
      check.(view, "log-out", "Alt+Shift+O")
      tap(view, "note-1")
      check.(view, "back", "Alt+Shift+ArrowLeft")

      keymap = ScreensWeb.ScreensLive.default_keymap()
      ids = keymap |> Keymap.actions() |> Enum.map(& &1.id)
      assert Enum.sort(ids) == [:back, :log_in, :log_out]

      for id <- ids do
        hotkey = Keymap.hotkey(keymap, id, :web)
        assert hotkey.modifiers != []
        refute Hotkey.single_character?(hotkey)
      end
    end

    test "a hotkey can be turned off (2.1.4)", %{conn: conn} do
      view = conn |> mount_view() |> tap("log-in") |> tap("note-1")
      send(view.pid, {:disable_hotkey, :back})

      {attrs, node} = button(view, "back")
      refute List.keymember?(attrs, "aria-keyshortcuts", 0)
      assert Floki.find(node, "kbd.lvn-hotkey") == []
    end

    test "a hotkey can be remapped and the new key works (2.1.4)", %{conn: conn} do
      view = conn |> mount_view() |> tap("log-in") |> tap("note-1")
      send(view.pid, {:remap_hotkey, :back, "Alt+Shift+B"})

      {attrs, node} = button(view, "back")
      assert {"aria-keyshortcuts", "Alt+Shift+B"} in attrs
      assert [_] = Floki.find(node, "kbd.lvn-hotkey")

      press(view, "back", "Alt+Shift+B")
      assert screen_name(view) == :notes
      assert screen_attr(view, "data-lvn-focus") == "note-1"
    end

    test "an invalid remap keeps the old hotkey and the view alive", %{conn: conn} do
      view = conn |> mount_view() |> tap("log-in") |> tap("note-1")

      log =
        capture_log([level: :warning], fn ->
          send(view.pid, {:remap_hotkey, :back, "Tab"})
          render(view)
        end)

      assert log =~ "Screens keymap not changed"
      assert Process.alive?(view.pid)
      {attrs, _} = button(view, "back")
      assert {"aria-keyshortcuts", "Alt+Shift+ArrowLeft"} in attrs
    end

    test "no inline style inside .lvn-app except the transition duration (1.4.x)",
         %{conn: conn} do
      view = conn |> mount_view() |> tap("log-in") |> tap("note-1")

      styled = view |> render() |> app_node() |> Floki.find("[style]")
      assert [{"div", attrs, _}] = styled
      assert {"id", "lvn-screen"} in attrs
      assert {"style", "--lvn-transition-duration:300ms"} in attrs
    end

    # The stylesheet link itself is asserted through `ScreensWeb.Layouts` in
    # examples/screens/test/screens_web/screens_live_test.exs; the shared
    # test layout here links no stylesheet.
    test "the library stylesheet turns transitions off under reduced motion (2.3.3)" do
      css = File.read!(Path.expand("../../../priv/static/live_view_native_ui.css", __DIR__))
      assert css =~ "prefers-reduced-motion: reduce"
    end
  end
end
