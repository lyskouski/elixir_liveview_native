defmodule LiveViewNative.UI.ScreenHostTest do
  # Tests `LiveViewNative.UI.ScreenHost` through
  # `LiveViewNativeTest.UI.ScreenHostLive`, routed at /ui/screens on the
  # shared test endpoint. See docs/adr/R-014.md.
  use ExUnit.Case, async: true
  use LiveViewNative.UI.Test

  import ExUnit.CaptureLog
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias LiveViewNative.UI.{ScreenHost, ScreenManager}
  alias LiveViewNative.UI.Action.{Hotkey, Keymap}
  alias LiveViewNativeTest.UI.ScreenHostLive

  @endpoint LiveViewNativeTest.Endpoint
  @path "/ui/screens"

  @home_ids ["home-title", "open"]
  @details_ids ["details-title", "details-count", "details-inc", "back"]

  setup do
    conn =
      build_conn()
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.put_req_header("accept", "text/html")

    {:ok, conn: conn}
  end

  # Helpers

  defp with_layout(conn) do
    Phoenix.Controller.put_root_layout(conn, html: {LiveViewNativeTest.UI.Layouts, :root})
  end

  defp mount_view(conn) do
    {:ok, view, _html} = live(conn, @path)
    view
  end

  # The LiveView's assigns, read the way `LiveViewNative.UI.Test` reads
  # them (docs/adr/R-014.md, assumption 7).
  defp assigns(view), do: :sys.get_state(view.pid).socket.assigns

  defp manager(view), do: view |> assigns() |> ScreenHost.manager()
  defp current(view), do: view |> assigns() |> ScreenHost.current_screen()

  defp app_node(html) do
    {:ok, doc} = Floki.parse_document(html)
    assert [node] = Floki.find(doc, "div.lvn-app")
    node
  end

  # The ids of the current screen's widgets in document (pre-)order. They
  # live inside the focus container `#lvn-screen` (docs/adr/R-063.md).
  defp ids(view) do
    view
    |> render()
    |> screen_node()
    |> Floki.children()
    |> Floki.find("[id]")
    |> Enum.flat_map(&Floki.attribute(&1, "id"))
  end

  defp screen_node(html) do
    assert [node] = html |> app_node() |> Floki.find("#lvn-screen")
    node
  end

  defp announcer_node(html) do
    assert [node] = html |> app_node() |> Floki.find("#lvn-announcer")
    node
  end

  defp attr(node, name) do
    case Floki.attribute(node, name) do
      [value] -> value
      [] -> nil
    end
  end

  defp nav(view), do: view |> render() |> screen_node() |> attr("data-lvn-nav")
  defp screen_name(view), do: view |> render() |> screen_node() |> attr("data-lvn-screen")
  defp focus_attr(view), do: view |> render() |> screen_node() |> attr("data-lvn-focus")
  defp announced(view), do: view |> render() |> announcer_node() |> Floki.text()

  # Inside .lvn-app, `tabindex` appears only on #lvn-screen, with -1, so the
  # container is a script focus target and never a Tab stop.
  defp only_container_tabindex?(html) do
    case html |> app_node() |> Floki.find("[tabindex]") do
      [node] -> attr(node, "id") == "lvn-screen" and attr(node, "tabindex") == "-1"
      _ -> false
    end
  end

  defp button(html, id) do
    assert [{"button", attrs, _} = node] = html |> app_node() |> Floki.find("button##{id}")
    {attrs, node}
  end

  defp present_ids(view, ids) do
    {:ok, doc} = view |> render() |> Floki.parse_document()
    Enum.filter(ids, &(Floki.find(doc, "[id=\"#{&1}\"]") != []))
  end

  defp hidden_nodes(view) do
    view |> render() |> app_node() |> Floki.find("[hidden], [aria-hidden], [inert]")
  end

  defp hotkey_params(hotkey) do
    %{"lvn_widget" => "back", "lvn_event" => "on_press", "lvn_hotkey" => hotkey}
  end

  defp compile(source) do
    name = "LiveViewNative.UI.ScreenHostTest.Compiled#{System.unique_integer([:positive])}"
    fn -> Code.compile_string(String.replace(source, "MODULE", name)) end
  end

  defp host_source(opts, body \\ "") do
    """
    defmodule MODULE do
      use Phoenix.LiveView
      use LiveViewNative.UI.ScreenHost#{opts}
      #{body}
    end
    """
  end

  describe "behaviour" do
    test "only :home is rendered after mount", %{conn: conn} do
      view = mount_view(conn)

      assert %LiveViewNative.UI.Widget{} = find(view, "home-title")
      assert find(view, "details-title") == nil
      assert present_ids(view, @details_ids) == []
      assert present_ids(view, @home_ids) == @home_ids
      assert current(view).name == :home
    end

    test "tap open makes :details current and removes :home from the DOM", %{conn: conn} do
      view = conn |> mount_view() |> tap("open")

      assert %LiveViewNative.UI.Widget{} = find(view, "details-title")
      assert find(view, "home-title") == nil
      assert present_ids(view, @home_ids) == []
      assert present_ids(view, @details_ids) == @details_ids
      assert ScreenManager.history(manager(view)) == [:home]
    end

    test "events reach the current screen and its assigns are stored", %{conn: conn} do
      view = conn |> mount_view() |> tap("open")
      assert_widget(view, id: "details-count", text: "Count: 0")

      view |> tap("details-inc") |> tap("details-inc")
      assert_widget(view, id: "details-count", text: "Count: 2")
    end

    test "back returns to :home and :details keeps its assigns", %{conn: conn} do
      view = conn |> mount_view() |> tap("open") |> tap("details-inc") |> tap("details-inc")

      tap(view, "back")
      assert %LiveViewNative.UI.Widget{} = find(view, "home-title")
      assert find(view, "details-title") == nil
      assert ScreenManager.history(manager(view)) == []

      tap(view, "open")
      assert_widget(view, id: "details-count", text: "Count: 2")
    end

    test "screen callbacks run in R-013's order on mount, push and pop", %{conn: conn} do
      view = mount_view(conn)
      assert current(view).assigns.trail == [:on_pre_enter, :on_enter]

      tap(view, "open")
      assert current(view).assigns.trail == [:on_pre_enter, :on_enter]

      tap(view, "back")

      assert current(view).assigns.trail ==
               [
                 :on_pre_enter,
                 :on_enter,
                 :open,
                 :on_pre_leave,
                 :on_leave,
                 :on_pre_enter,
                 :on_enter
               ]

      tap(view, "open")

      assert current(view).assigns.trail ==
               [
                 :on_pre_enter,
                 :on_enter,
                 :back,
                 :on_pre_leave,
                 :on_leave,
                 :on_pre_enter,
                 :on_enter
               ]
    end

    test "screen mount/2 receives the LiveView params", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path <> "?from=test")
      assert current(view).assigns.params == %{"from" => "test"}
    end

    test "a forged event for a widget of another screen is rejected", %{conn: conn} do
      view = conn |> mount_view() |> tap("open")
      before = manager(view)

      log =
        capture_log([level: :warning], fn ->
          render_hook(view, "open", %{"lvn_widget" => "open", "lvn_event" => "on_press"})
        end)

      assert log =~ ":unknown_widget"
      assert length(String.split(log, "ignored a widget event")) == 2
      assert Process.alive?(view.pid)
      # No screen's handle_event/3 ran: the manager is exactly the same.
      assert manager(view) == before
      assert current(view).name == :details
    end

    test "raw phx events still reach the LiveView's own handle_event/3", %{conn: conn} do
      view = mount_view(conn)
      render_hook(view, "ping", %{})
      render_hook(view, "ping", %{"value" => "x"})

      assert assigns(view).pings == 2
      assert current(view).name == :home
    end

    test "push_screen/2 and switch_screen/2 navigate from handle_info/2", %{conn: conn} do
      view = mount_view(conn)

      send(view.pid, {:push_screen, :details})
      assert render(view) =~ "details-title"
      assert current(view).name == :details
      assert ScreenManager.history(manager(view)) == [:home]
      assert assigns(view).page_title == "Details"

      send(view.pid, {:switch_screen, :home})
      assert render(view) =~ "home-title"
      assert ScreenManager.history(manager(view)) == []
      assert assigns(view).page_title == "Home"
    end

    test "pop_screen/1 on the first screen returns the socket unchanged", %{conn: conn} do
      view = mount_view(conn)
      before = manager(view)

      send(view.pid, {:pop_screen, self()})
      assert_receive {:popped, true}
      assert Process.alive?(view.pid)
      assert manager(view) == before
      assert current(view).name == :home
    end

    test "pop_screen/1 after a push goes back", %{conn: conn} do
      view = conn |> mount_view() |> tap("open")

      send(view.pid, {:pop_screen, self()})
      assert_receive {:popped, false}
      assert current(view).name == :home
      assert assigns(view).page_title == "Home"
    end

    test "the navigation helpers and readers raise without a screen manager" do
      socket = %Phoenix.LiveView.Socket{}

      for fun <- [
            fn -> ScreenHost.pop_screen(socket) end,
            fn -> ScreenHost.push_screen(socket, :home) end,
            fn -> ScreenHost.switch_screen(socket, :home) end,
            fn -> ScreenHost.manager(%{}) end,
            fn -> ScreenHost.current_screen(:nope) end
          ] do
        assert_raise ArgumentError, ~r/LiveView that uses LiveViewNative\.UI\.ScreenHost/, fun
      end
    end

    test "the LiveView has one screen manager assign and the generated callbacks" do
      assert ScreenHostLive.__lvn_ui_screen_host__() == %{
               screens: [
                 LiveViewNativeTest.UI.Screens.Home,
                 LiveViewNativeTest.UI.Screens.Details
               ]
             }

      assert function_exported?(ScreenHostLive, :widget_tree, 1)
      assert function_exported?(ScreenHostLive, :handle_event, 3)
    end
  end

  describe "use LiveViewNative.UI.ScreenHost" do
    test "a missing :screens raises ArgumentError" do
      assert_raise ArgumentError,
                   ~r/requires :screens, a non-empty literal list of modules that use LiveViewNative\.UI\.Screen/,
                   compile(host_source(""))
    end

    test "an empty :screens raises ArgumentError" do
      assert_raise ArgumentError,
                   ~r/requires :screens, a non-empty literal list/,
                   compile(host_source(", screens: []"))
    end

    test "a :screens value that is not a literal list raises ArgumentError" do
      assert_raise ArgumentError,
                   ~r/expects :screens to be a literal list of screen modules, got: @screens/,
                   compile(host_source(", screens: @screens"))
    end

    test "a module that is not a screen raises ArgumentError" do
      assert_raise ArgumentError,
                   ~r/ScreenHost: String in :screens is not a screen, add `use LiveViewNative\.UI\.Screen/,
                   compile(host_source(", screens: [LiveViewNativeTest.UI.Screens.Home, String]"))

      assert_raise ArgumentError,
                   ~r/"home" in :screens is not a screen/,
                   compile(host_source(~s(, screens: ["home"])))
    end

    test "two screens with the same name raise ArgumentError" do
      assert_raise ArgumentError,
                   ~r/LiveViewNativeTest\.UI\.Screens\.A and LiveViewNativeTest\.UI\.Screens\.OtherA in :screens are both named :a, screen names must be unique/,
                   compile(
                     host_source(
                       ", screens: [LiveViewNativeTest.UI.Screens.A, LiveViewNativeTest.UI.Screens.OtherA]"
                     )
                   )

      assert_raise ArgumentError,
                   ~r/are both named :home/,
                   compile(
                     host_source(
                       ", screens: [LiveViewNativeTest.UI.Screens.Home, LiveViewNativeTest.UI.Screens.Home]"
                     )
                   )
    end

    test "an unknown option such as :title raises ArgumentError" do
      assert_raise ArgumentError,
                   # R-016 added :transition to the allowed options.
                   ~r/got the unknown option :title, allowed options are: \[:screens, :widgets, :transition\]/,
                   compile(
                     host_source(~s(, screens: [LiveViewNativeTest.UI.Screens.Home], title: "x"))
                   )
    end

    test "must come after use Phoenix.LiveView" do
      source = """
      defmodule MODULE do
        use LiveViewNative.UI.ScreenHost, screens: [LiveViewNativeTest.UI.Screens.Home]
      end
      """

      assert_raise ArgumentError, ~r/must come after use Phoenix\.LiveView/, compile(source)
    end

    test "a host that defines widget_tree/1 raises CompileError" do
      source =
        host_source(
          ", screens: [LiveViewNativeTest.UI.Screens.Home]",
          "def widget_tree(_assigns), do: nil"
        )

      assert_raise CompileError, ~r/defines widget_tree\/1 for you/, compile(source)
    end

    test "aliases and :widgets are accepted; no mount/3 or handle_event/3 is needed" do
      source = """
      defmodule MODULE do
        use Phoenix.LiveView
        alias LiveViewNativeTest.UI.Screens

        use LiveViewNative.UI.ScreenHost,
          screens: [Screens.Home],
          widgets: [LiveViewNative.UI.Widgets.Text]
      end
      """

      assert [{module, _binary}] = compile(source).()
      assert module.__lvn_ui_screen_host__() == %{screens: [LiveViewNativeTest.UI.Screens.Home]}
      assert module.__lvn_ui_app__().widgets == [LiveViewNative.UI.Widgets.Text]
      assert function_exported?(module, :handle_event, 3)
    end
  end

  describe "accessibility" do
    test "page titled (2.4.2)", %{conn: conn} do
      body = conn |> with_layout() |> get(@path) |> html_response(200)
      assert body =~ "<title>Home</title>"

      {:ok, view, _html} = live(with_layout(conn), @path)
      assert page_title(view) == "Home"

      tap(view, "open")
      assert page_title(view) == "Details"
      assert assigns(view).page_title == "Details"

      tap(view, "back")
      assert page_title(view) == "Home"
      assert assigns(view).page_title == "Home"
    end

    test "role, name, value and state (1.3.1, 4.1.2)", %{conn: conn} do
      view = mount_view(conn)

      assert_widget(view,
        id: "open",
        role: :button,
        name: "Open details",
        state: [disabled: false]
      )

      tap(view, "open")
      assert_widget(view, id: "back", role: :button, name: "Back", state: [disabled: false])
      assert_widget(view, id: "details-inc", role: :button, name: "Add one")
      assert_widget(view, id: "details-count", role: :text, name: "Count: 0")

      tap(view, "details-inc")
      assert_widget(view, id: "details-count", role: :text, name: "Count: 1")
    end

    test "the whole tree is accessible on every screen (1.1.1, 1.3.1, 2.1.1, 2.1.4, 4.1.2)",
         %{conn: conn} do
      conn
      |> mount_view()
      |> assert_accessible()
      |> tap("open")
      |> assert_accessible()
      |> tap("details-inc")
      |> assert_accessible()
      |> tap("back")
      |> assert_accessible()
    end

    test "no hidden screen: no hidden, aria-hidden or inert subtree (1.3.1, 2.4.3)",
         %{conn: conn} do
      view = mount_view(conn)
      assert hidden_nodes(view) == []

      tap(view, "open")
      hidden = hidden_nodes(view)

      # The only aria-hidden element allowed is the visible hotkey hint of
      # Button#back, which repeats the button's aria-keyshortcuts.
      assert [{"kbd", attrs, _children}] = hidden
      assert {"class", "lvn-hotkey"} in attrs
      assert {"aria-hidden", "true"} in attrs
      refute List.keymember?(attrs, "hidden", 0)
      refute List.keymember?(attrs, "inert", 0)
    end

    test "native buttons, and only the screen container has a tabindex (-1), so Tab reaches every control (2.1.1, 2.1.2)",
         %{conn: conn} do
      view = mount_view(conn)
      html = render(view)
      {attrs, _} = button(html, "open")
      assert {"type", "button"} in attrs
      assert only_container_tabindex?(html)

      tap(view, "open")
      html = render(view)

      for id <- ["details-inc", "back"] do
        {attrs, _} = button(html, id)
        assert {"type", "button"} in attrs
      end

      assert only_container_tabindex?(html)

      tap(view, "back")
      assert only_container_tabindex?(render(view))
    end

    test "focus order is the tree pre-order on each screen (2.4.3)", %{conn: conn} do
      view = mount_view(conn)
      assert ids(view) == @home_ids

      tap(view, "open")
      assert ids(view) == @details_ids
    end

    test "the back hotkey is exposed on :details and returns to :home (2.1.4)", %{conn: conn} do
      view = mount_view(conn)

      # No widget on :home names :back, so nothing announces the hotkey.
      refute render(view) =~ "aria-keyshortcuts"

      tap(view, "open")
      {attrs, node} = view |> render() |> button("back")
      assert {"aria-keyshortcuts", "Alt+Shift+ArrowLeft"} in attrs
      assert [{"kbd", kbd_attrs, _}] = Floki.find(node, "kbd.lvn-hotkey")
      assert {"aria-hidden", "true"} in kbd_attrs

      render_hook(view, "back", hotkey_params("Alt+Shift+ArrowLeft"))
      assert current(view).name == :home
      assert %LiveViewNative.UI.Widget{} = find(view, "home-title")
    end

    test "the back hotkey can be turned off (2.1.4)", %{conn: conn} do
      view = conn |> mount_view() |> tap("open")
      send(view.pid, {:disable_hotkey, :back})

      {attrs, node} = view |> render() |> button("back")
      refute List.keymember?(attrs, "aria-keyshortcuts", 0)
      assert Floki.find(node, "kbd.lvn-hotkey") == []
    end

    test "the back hotkey can be remapped; the old one is stale (2.1.4)", %{conn: conn} do
      view = conn |> mount_view() |> tap("open")
      send(view.pid, {:remap, :back, "Alt+Shift+B"})

      {attrs, _} = view |> render() |> button("back")
      assert {"aria-keyshortcuts", "Alt+Shift+B"} in attrs

      log =
        capture_log([level: :warning], fn ->
          render_hook(view, "back", hotkey_params("Alt+Shift+ArrowLeft"))
        end)

      assert log =~ ":stale_hotkey"
      assert current(view).name == :details

      render_hook(view, "back", hotkey_params("Alt+Shift+B"))
      assert current(view).name == :home
    end

    test "the default back hotkey has a modifier and is not a single character (2.1.4)" do
      hotkey = Keymap.hotkey(ScreenHostLive.default_keymap(), :back, :web)

      assert Hotkey.to_aria(hotkey) == "Alt+Shift+ArrowLeft"
      assert hotkey.modifiers != []
      refute Hotkey.single_character?(hotkey)
    end

    test "the host adds no inline style (1.4.1, 1.4.3, 1.4.4, 1.4.10, 1.4.11)", %{conn: conn} do
      view = mount_view(conn)
      assert view |> render() |> app_node() |> Floki.find("[style]") == []

      tap(view, "open")
      assert view |> render() |> app_node() |> Floki.find("[style]") == []
    end

    test "the R-014 focus and announcement gap is closed and documented (2.4.3, 4.1.3)" do
      {:docs_v1, _, _, _, %{"en" => moduledoc}, _, _} = Code.fetch_docs(ScreenHost)
      refute moduledoc =~ "Known gap"
      refute moduledoc =~ "focus is not moved"
      assert moduledoc =~ "## Focus and announcements"
      assert moduledoc =~ "LvnScreen"
      assert moduledoc =~ ~s(id="lvn-announcer")
      assert moduledoc =~ "prefers-reduced-motion"
      assert moduledoc =~ "distinct titles"

      # R-014's ADR keeps its record of the gap; R-063's ADR closes it.
      adr = File.read!(Path.expand("../../../docs/adr/R-014.md", __DIR__))
      assert adr =~ "Known gap: focus and announcement on a switch (2.4.3, 4.1.3)"
      assert File.exists?(Path.expand("../../../docs/adr/R-063.md", __DIR__))
    end
  end

  describe "focus and announcements (R-063)" do
    test "mount: one focus container and one empty live region (1.3.1, 4.1.2, 4.1.3)",
         %{conn: conn} do
      html = conn |> mount_view() |> render()
      app = app_node(html)

      assert [screen] =
               Floki.find(
                 app,
                 ~s(#lvn-screen.lvn-screen[phx-hook="LvnScreen"][tabindex="-1"]) <>
                   ~s([data-lvn-screen="home"][data-lvn-nav="0"])
               )

      assert Floki.find(app, ".lvn-screen") == [screen]
      assert attr(screen, "data-lvn-focus") == nil
      assert attr(screen, "role") == nil
      assert attr(screen, "aria-label") == nil
      assert attr(screen, "phx-update") == nil

      assert [announcer] =
               Floki.find(
                 app,
                 ~s(#lvn-announcer.lvn-visually-hidden[role="status"][aria-live="polite"]) <>
                   ~s([aria-atomic="true"])
               )

      assert Floki.text(announcer) == ""
      assert attr(announcer, "phx-update") == nil
      assert attr(announcer, "style") == nil
    end

    test "every widget is inside #lvn-screen and #lvn-announcer is outside it (4.1.3)",
         %{conn: conn} do
      view = mount_view(conn)

      for {expected, step} <- [{@home_ids, & &1}, {@details_ids, &tap(&1, "open")}] do
        step.(view)
        html = render(view)
        screen = screen_node(html)

        for id <- expected do
          assert [_] = Floki.find(screen, "##{id}"), "#{id} is not inside #lvn-screen"
        end

        assert Floki.find(screen, "#lvn-announcer") == []

        # The container and the announcer are siblings, direct children of
        # .lvn-app, so the announcer is not replaced with the screen.
        assert {"div", _, [{"div", _, _} = first, {"div", _, _} = second]} = app_node(html)

        assert attr(first, "id") == "lvn-screen"
        assert attr(second, "id") == "lvn-announcer"
      end
    end

    test "push: the counter goes up, no return focus, the title is announced (2.4.3, 4.1.3)",
         %{conn: conn} do
      view = conn |> mount_view() |> tap("open")

      assert screen_name(view) == "details"
      assert nav(view) == "1"
      assert focus_attr(view) == nil
      assert announced(view) == "Details"
    end

    test "an event that does not navigate changes neither the counter nor the announcement (2.4.3, 4.1.3)",
         %{conn: conn} do
      view = conn |> mount_view() |> tap("open")
      before = {nav(view), announced(view), focus_attr(view)}

      tap(view, "details-inc")
      assert_widget(view, id: "details-count", text: "Count: 1")
      assert {nav(view), announced(view), focus_attr(view)} == before
    end

    test "back: return focus names the opener and the title is announced (2.4.3, 4.1.3)",
         %{conn: conn} do
      view = conn |> mount_view() |> tap("open") |> tap("back")

      assert screen_name(view) == "home"
      assert nav(view) == "2"
      assert focus_attr(view) == "open"
      assert announced(view) == "Home"

      # The next push clears the return focus again.
      tap(view, "open")
      assert nav(view) == "3"
      assert focus_attr(view) == nil
      assert announced(view) == "Details"
    end

    test "back by hotkey gives the same result as a click (2.1.1, 2.1.4, 2.4.3)",
         %{conn: conn} do
      clicked = conn |> mount_view() |> tap("open") |> tap("back")
      keyed = conn |> mount_view() |> tap("open")
      render_hook(keyed, "back", hotkey_params("Alt+Shift+ArrowLeft"))

      for view <- [clicked, keyed] do
        assert screen_name(view) == "home"
        assert nav(view) == "2"
        assert focus_attr(view) == "open"
        assert announced(view) == "Home"
      end
    end

    test "push_screen/2, switch_screen/2 and pop_screen/1 each count and announce", %{conn: conn} do
      view = mount_view(conn)

      send(view.pid, {:push_screen, :details})
      assert nav(view) == "1"
      assert announced(view) == "Details"
      assert focus_attr(view) == nil

      # push_screen/2 records no return focus, so the pop focuses the container.
      send(view.pid, {:pop_screen, self()})
      assert_receive {:popped, false}
      assert nav(view) == "2"
      assert announced(view) == "Home"
      assert focus_attr(view) == nil

      send(view.pid, {:push_screen, :details})
      send(view.pid, {:switch_screen, :home})
      assert nav(view) == "4"
      assert announced(view) == "Home"
      assert focus_attr(view) == nil
    end

    test "pop_screen/1 on the first screen changes neither the counter nor the announcement",
         %{conn: conn} do
      view = mount_view(conn)

      send(view.pid, {:pop_screen, self()})
      assert_receive {:popped, true}
      assert nav(view) == "0"
      assert announced(view) == ""

      view |> tap("open") |> tap("back")
      send(view.pid, {:pop_screen, self()})
      assert_receive {:popped, true}
      assert nav(view) == "2"
      assert announced(view) == "Home"
      assert focus_attr(view) == "open"
    end

    test "accessible on :home, :details and :home after back, with no style attribute (2.1.1, 2.1.2, 2.4.3)",
         %{conn: conn} do
      view = mount_view(conn)

      for step <- [& &1, &tap(&1, "open"), &tap(&1, "back")] do
        step.(view)
        assert_accessible(view)
        html = render(view)
        assert only_container_tabindex?(html)
        assert html |> app_node() |> Floki.find("[style]") == []
      end
    end

    test "a plain App renders no screen container and no live region, byte for byte as before",
         %{conn: conn} do
      counter = LiveViewNativeTest.UI.CounterAppLive
      {:ok, view, _html} = live(conn, "/ui/counter")
      {:ok, doc} = view |> render() |> Floki.parse_document()

      assert Floki.find(doc, ".lvn-screen") == []
      assert Floki.find(doc, "#lvn-announcer") == []
      assert Floki.find(doc, ~s([phx-hook="LvnScreen"])) == []
      assert counter.__lvn_ui_inner_wrap__() == nil

      # The disconnected render is the server's HTML as sent, so it can be
      # compared byte for byte with the literal wrapper around the renderer.
      {:ok, inner} =
        LiveViewNative.UI.HTMLRenderer.render_to_string(
          counter.widget_tree(%{count: 0, disabled: MapSet.new()})
        )

      body = conn |> get("/ui/counter") |> html_response(200)
      assert body =~ ~s(<div class="lvn-app">) <> inner <> "</div>"
    end

    test "the host module names its wrapper" do
      assert ScreenHostLive.__lvn_ui_inner_wrap__() == {ScreenHost, :__wrap_screen__}
    end

    test "titles and screen names are HTML-escaped" do
      {:ok, screen} = LiveViewNative.UI.Screen.new(LiveViewNativeTest.UI.Screens.Home)
      {:ok, details} = LiveViewNative.UI.Screen.new(LiveViewNativeTest.UI.Screens.Details)

      manager =
        ScreenManager.new()
        |> ScreenManager.add(screen)
        |> ScreenManager.add(details)
        |> ScreenManager.push(:details, return_focus: ~s(a"b))
        |> ScreenManager.pop()
        |> elem(1)

      html =
        %{lvn_screen_manager: manager}
        |> then(&ScreenHost.__wrap_screen__("<p>x</p>", &1))
        |> IO.iodata_to_binary()

      assert html =~ ~s(data-lvn-focus="a&quot;b")
      assert html =~ "<p>x</p>"
    end
  end

  # R-015: `LiveViewNativeTest.UI.RetainHostLive` hosts :form
  # (`retain: false`, first), :kept_form, :lazy_details (`lazy: true`) and
  # :other. Every screen `mount/2` sends `{:screen_mounted, name}` to the
  # test process, from the disconnected mount (which runs in the test
  # process) and from the connected one (through `:"$callers"`).

  @retain_path "/ui/screens/retain"

  defp mount_retain(conn) do
    {:ok, view, _html} = live(conn, @retain_path)
    view
  end

  defp mounted_names(acc \\ []) do
    receive do
      {:screen_mounted, name} -> mounted_names([name | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end

  defp count(list, item), do: Enum.count(list, &(&1 == item))

  # The children of #lvn-screen as HTML, without the container's own
  # `data-lvn-*` attributes, to compare a screen before and after a remount.
  defp screen_body(view) do
    view |> render() |> screen_node() |> Floki.children() |> Floki.raw_html()
  end

  defp value_text(view),
    do: view |> render() |> Floki.parse_document!() |> Floki.find("#form-value") |> Floki.text()

  describe "retain: and lazy: (R-015)" do
    test "a lazy screen is mounted on neither page-load mount, then once on first entry",
         %{conn: conn} do
      view = mount_retain(conn)
      mounted = mounted_names()

      # The probe works on both mounts: every eager screen reported twice.
      for name <- [:form, :kept_form, :other], do: assert(count(mounted, name) == 2)
      assert count(mounted, :lazy_details) == 0
      refute ScreenManager.mounted?(manager(view), :lazy_details)

      tap(view, "form-open-lazy")
      assert mounted_names() |> count(:lazy_details) == 1
      assert ScreenManager.mounted?(manager(view), :lazy_details)

      # Back and in again: a retained lazy screen is not mounted again.
      view |> tap("back") |> tap("form-open-lazy")
      assert mounted_names() |> count(:lazy_details) == 0
    end

    test "retain: false shows the mounted defaults after back", %{conn: conn} do
      view = mount_retain(conn)
      mounted_names()

      tap(view, "form-edit")
      assert_widget(view, id: "form-value", text: "Value: changed")

      tap(view, "form-open-other")
      refute ScreenManager.mounted?(manager(view), :form)
      assert mounted_names() == []

      tap(view, "back")
      assert_widget(view, id: "form-value", text: "Value: default")
      refute render(view) =~ "Value: changed"
      assert mounted_names() == [:form]
      assert current(view).assigns.params == %{}
    end

    test "retain: true shows the changed value after back", %{conn: conn} do
      view = conn |> mount_retain() |> tap("form-open-kept")

      tap(view, "kept-edit")
      assert_widget(view, id: "kept-value", text: "Value: changed")

      view |> tap("kept-open-other") |> tap("back")
      assert current(view).name == :kept_form
      assert_widget(view, id: "kept-value", text: "Value: changed")
      assert ScreenManager.mounted?(manager(view), :kept_form)
    end

    test "focus moves and the title is announced after a lazy mount and a remount (2.4.3, 4.1.3)",
         %{conn: conn} do
      view = mount_retain(conn)

      tap(view, "form-open-lazy")
      assert screen_name(view) == "lazy_details"
      assert nav(view) == "1"
      assert focus_attr(view) == nil
      assert announced(view) == "Lazy details"

      tap(view, "back")
      assert screen_name(view) == "form"
      assert nav(view) == "2"
      assert announced(view) == "Form"

      # The live region keeps its role and politeness.
      assert [_] =
               view
               |> render()
               |> app_node()
               |> Floki.find(~s(#lvn-announcer[role="status"][aria-live="polite"]))
    end

    test "back to a remounted screen returns focus to its opener, which exists (2.4.3)",
         %{conn: conn} do
      view = conn |> mount_retain() |> tap("form-edit") |> tap("form-open-other")
      tap(view, "back")

      assert current(view).name == :form
      assert focus_attr(view) == "form-open-other"
      assert present_ids(view, ["form-open-other"]) == ["form-open-other"]
      assert ScreenManager.return_focus(manager(view)) == "form-open-other"
    end

    test "page title follows lazy and remounted screens (2.4.2)", %{conn: conn} do
      {:ok, view, _html} = live(with_layout(conn), @retain_path)
      assert page_title(view) == "Form"

      for {id, title} <- [
            {"form-open-lazy", "Lazy details"},
            {"back", "Form"},
            {"form-open-other", "Other"},
            {"back", "Form"}
          ] do
        tap(view, id)
        assert page_title(view) == title
        assert assigns(view).page_title == title
      end
    end

    test "only the current screen is in the DOM, with no hidden subtree (1.3.1, 2.4.3)",
         %{conn: conn} do
      view = mount_retain(conn)

      form_ids = [
        "form-value",
        "form-edit",
        "form-open-other",
        "form-open-kept",
        "form-open-lazy"
      ]

      other_ids = ["lazy-title", "other-title", "kept-value", "back"]

      assert present_ids(view, form_ids) == form_ids
      assert present_ids(view, other_ids) == []
      assert hidden_nodes(view) == []

      tap(view, "form-open-lazy")
      assert present_ids(view, ["lazy-title", "back"]) == ["lazy-title", "back"]
      assert present_ids(view, form_ids ++ ["other-title", "kept-value"]) == []

      # The only aria-hidden element is the hotkey hint of Button#back.
      assert [{"kbd", attrs, _}] = hidden_nodes(view)
      assert {"class", "lvn-hotkey"} in attrs

      tap(view, "back")
      assert present_ids(view, form_ids) == form_ids
      assert present_ids(view, other_ids) == []
      assert hidden_nodes(view) == []
    end

    test "the back hotkey returns to a remounted screen without a pointer (2.1.1, 2.1.4)",
         %{conn: conn} do
      view = conn |> mount_retain() |> tap("form-edit") |> tap("form-open-other")
      mounted_names()

      render_hook(view, "back", hotkey_params("Alt+Shift+ArrowLeft"))
      assert current(view).name == :form
      assert value_text(view) == "Value: default"
      assert mounted_names() == [:form]
      assert focus_attr(view) == "form-open-other"
      assert announced(view) == "Form"

      # On the first screen there is no Button#back: the hotkey event is
      # rejected and logged, and the LiveView keeps running.
      log =
        capture_log([level: :warning], fn ->
          render_hook(view, "back", hotkey_params("Alt+Shift+ArrowLeft"))
        end)

      assert log =~ "ignored a widget event"
      assert Process.alive?(view.pid)
      assert current(view).name == :form
    end

    test "a remounted screen renders the same roles, names, values and states (4.1.2)",
         %{conn: conn} do
      view = mount_retain(conn)
      fresh = screen_body(view)

      view |> tap("form-edit") |> tap("form-open-other") |> tap("back")
      assert screen_body(view) == fresh

      assert_widget(view, id: "form-value", role: :text, name: "Value: default")
      assert_widget(view, id: "form-edit", role: :button, name: "Edit", state: [disabled: false])
      assert_accessible(view)
      assert only_container_tabindex?(render(view))
    end
  end

  # R-016: `LiveViewNativeTest.UI.TransitionHostLive` hosts :home and
  # :details like `ScreenHostLive`, with
  # `SlideTransition.new(direction: :left, duration: 300)` as its default.

  alias LiveViewNative.UI.Transition.{
    FadeTransition,
    NoTransition,
    SlideTransition,
    SwapTransition
  }

  @transition_path "/ui/screens/transition"

  @all_transitions [
    NoTransition.new(),
    FadeTransition.new(),
    SlideTransition.new(direction: :down),
    SwapTransition.new(duration: 250)
  ]

  defp mount_transition(conn) do
    {:ok, view, _html} = live(conn, @transition_path)
    view
  end

  defp screen_class(view), do: view |> render() |> screen_node() |> attr("class")
  defp screen_style(view), do: view |> render() |> screen_node() |> attr("style")

  # The attributes of #lvn-screen and of every ancestor inside .lvn-app
  # (that is, .lvn-app itself) that would hide or busy the screen.
  defp hiding_attrs(view) do
    html = render(view)
    {_, app_attrs, _} = app_node(html)
    {_, screen_attrs, _} = screen_node(html)

    for {name, _} <- app_attrs ++ screen_attrs,
        name in ["aria-hidden", "inert", "hidden", "aria-busy"],
        do: name
  end

  describe "transitions (R-016)" do
    test "no transition class and no style on mount", %{conn: conn} do
      view = mount_transition(conn)
      assert screen_class(view) == "lvn-screen"
      assert screen_style(view) == nil
      refute render(view) =~ "lvn-transition"
      assert nav(view) == "0"
    end

    test "a push plays the default slide, and back plays it reversed", %{conn: conn} do
      view = conn |> mount_transition() |> tap("open")

      assert screen_class(view) == "lvn-screen lvn-transition lvn-transition--slide-left"
      assert screen_style(view) == "--lvn-transition-duration:300ms"

      assert [_] =
               view
               |> render()
               |> app_node()
               |> Floki.find(
                 ~s(#lvn-screen.lvn-screen.lvn-transition.lvn-transition--slide-left) <>
                   ~s([style="--lvn-transition-duration:300ms"])
               )

      tap(view, "back")
      assert screen_class(view) == "lvn-screen lvn-transition lvn-transition--slide-right"
      assert screen_style(view) == "--lvn-transition-duration:300ms"
    end

    test "back by hotkey plays the same reversed slide (2.1.4)", %{conn: conn} do
      view = conn |> mount_transition() |> tap("open")
      render_hook(view, "back", hotkey_params("Alt+Shift+ArrowLeft"))

      assert current(view).name == :home
      assert screen_class(view) == "lvn-screen lvn-transition lvn-transition--slide-right"
    end

    test "the manager reads the host's default transition" do
      assert LiveViewNativeTest.UI.TransitionHostLive.__lvn_ui_screen_transition__() ==
               SlideTransition.new(direction: :left, duration: 300)

      assert ScreenHostLive.__lvn_ui_screen_transition__() == NoTransition.new()
    end

    test "a host without :transition renders no transition class and no style", %{conn: conn} do
      view = mount_view(conn)

      steps = [
        &tap(&1, "open"),
        &tap(&1, "back"),
        fn view -> send(view.pid, {:push_screen, :details}) && view end,
        fn view -> send(view.pid, {:switch_screen, :home}) && view end
      ]

      for step <- steps do
        step.(view)
        assert screen_class(view) == "lvn-screen"
        assert screen_style(view) == nil
        refute render(view) =~ "lvn-transition"
      end

      assert nav(view) == "4"
    end

    test "push_screen/3, switch_screen/3 and pop_screen/2 render the given transition",
         %{conn: conn} do
      view = mount_transition(conn)

      send(view.pid, {:push_screen, :details, [transition: FadeTransition.new(duration: 250)]})
      assert screen_class(view) == "lvn-screen lvn-transition lvn-transition--fade"
      assert screen_style(view) == "--lvn-transition-duration:250ms"

      send(view.pid, {:switch_screen, :home, [transition: SwapTransition.new()]})
      assert screen_class(view) == "lvn-screen lvn-transition lvn-transition--swap"
      assert screen_style(view) == "--lvn-transition-duration:400ms"

      send(view.pid, {:push_screen, :details, []})
      assert screen_class(view) == "lvn-screen lvn-transition lvn-transition--slide-left"

      send(view.pid, {:pop_screen, self(), [transition: SlideTransition.new(direction: :up)]})
      assert_receive {:popped, false}
      assert screen_class(view) == "lvn-screen lvn-transition lvn-transition--slide-up"

      send(view.pid, {:push_screen, :details, [transition: NoTransition.new()]})
      assert screen_class(view) == "lvn-screen"
      assert screen_style(view) == nil
    end

    test "a pop on the first screen changes neither the class nor the counter", %{conn: conn} do
      view = conn |> mount_transition() |> tap("open") |> tap("back")
      before = {screen_class(view), nav(view)}

      send(view.pid, {:pop_screen, self(), [transition: FadeTransition.new()]})
      assert_receive {:popped, true}
      assert {screen_class(view), nav(view)} == before
    end

    test "the helpers reject an unknown option or an invalid transition, naming themselves" do
      {:ok, home} = LiveViewNative.UI.Screen.new(LiveViewNativeTest.UI.Screens.Home)
      {:ok, details} = LiveViewNative.UI.Screen.new(LiveViewNativeTest.UI.Screens.Details)
      manager = ScreenManager.new() |> ScreenManager.add(home) |> ScreenManager.add(details)
      socket = %Phoenix.LiveView.Socket{assigns: %{__changed__: %{}, lvn_screen_manager: manager}}

      assert_raise ArgumentError,
                   ~r/^push_screen\/3 got the unknown option :return_focus, allowed options are: \[:transition\]/,
                   fn -> ScreenHost.push_screen(socket, :details, return_focus: "x") end

      assert_raise ArgumentError, ~r/^switch_screen\/3 got the unknown option :foo/, fn ->
        ScreenHost.switch_screen(socket, :details, foo: 1)
      end

      assert_raise ArgumentError, ~r/^pop_screen\/2 expects :transition .* got: :fade/, fn ->
        ScreenHost.pop_screen(socket, transition: :fade)
      end

      assert_raise ArgumentError, ~r/^push_screen\/3 expects :transition/, fn ->
        ScreenHost.push_screen(socket, :details, transition: %SlideTransition{direction: :x})
      end
    end
  end

  describe "use LiveViewNative.UI.ScreenHost, transition: (R-016)" do
    test ":fade fails to compile, naming the four allowed transition modules" do
      error =
        assert_raise ArgumentError,
                     compile(
                       host_source(
                         ", screens: [LiveViewNativeTest.UI.Screens.Home], transition: :fade"
                       )
                     )

      assert error.message =~ "expects :transition"
      assert error.message =~ "got: :fade"

      for module <- ~w(NoTransition FadeTransition SlideTransition SwapTransition) do
        assert error.message =~ "LiveViewNative.UI.Transition.#{module}"
      end
    end

    test "a variable, a module attribute and an unknown struct fail to compile" do
      for value <- [
            "@t",
            "transition",
            "%URI{}",
            "%LiveViewNative.UI.Transition.FadeTransition{speed: 1}",
            "%LiveViewNative.UI.Transition.SlideTransition{direction: :diagonal}",
            "LiveViewNative.UI.Transition.FadeTransition.new(duration: some_var)",
            "String.new()"
          ] do
        assert_raise ArgumentError,
                     ~r/expects :transition to be a literal %Module\{\} or Module\.new/,
                     compile(
                       host_source(
                         ", screens: [LiveViewNativeTest.UI.Screens.Home], transition: #{value}"
                       )
                     )
      end
    end

    test "new/1 errors propagate at compile time" do
      assert_raise ArgumentError,
                   ~r/FadeTransition\.new\/1 expects :duration to be an integer from 0 to 5000 \(milliseconds\), got: 9000/,
                   compile(
                     host_source(
                       ", screens: [LiveViewNativeTest.UI.Screens.Home], " <>
                         "transition: LiveViewNative.UI.Transition.FadeTransition.new(duration: 9000)"
                     )
                   )
    end

    test "a struct literal, a new/1 call and an aliased new/0 call compile" do
      for {prelude, value, expected} <- [
            {"", "%LiveViewNative.UI.Transition.FadeTransition{duration: 250}",
             FadeTransition.new(duration: 250)},
            {"", "LiveViewNative.UI.Transition.SlideTransition.new(direction: :up)",
             SlideTransition.new(direction: :up)},
            {"alias LiveViewNative.UI.Transition, as: T", "T.SwapTransition.new()",
             SwapTransition.new()}
          ] do
        source = """
        defmodule MODULE do
          use Phoenix.LiveView
          #{prelude}

          use LiveViewNative.UI.ScreenHost,
            screens: [LiveViewNativeTest.UI.Screens.Home],
            transition: #{value}
        end
        """

        assert [{module, _binary}] = compile(source).()
        assert module.__lvn_ui_screen_transition__() == expected
      end
    end
  end

  describe "transitions and accessibility (R-016)" do
    test "nothing is hidden or busy on #lvn-screen or .lvn-app after any transition (1.3.1, 4.1.2)",
         %{conn: conn} do
      for transition <- @all_transitions do
        view = mount_transition(conn)
        send(view.pid, {:push_screen, :details, [transition: transition]})
        assert current(view).name == :details
        assert hiding_attrs(view) == [], inspect(transition)

        # Only the hotkey hint is aria-hidden, as without a transition.
        assert [{"kbd", _, _}] = hidden_nodes(view)
      end
    end

    test "the announcer holds the new title and stays a sibling of #lvn-screen (4.1.3)",
         %{conn: conn} do
      for transition <- @all_transitions do
        view = mount_transition(conn)
        send(view.pid, {:push_screen, :details, [transition: transition]})
        html = render(view)

        assert announced(view) == "Details"
        assert Floki.find(screen_node(html), "#lvn-announcer") == []

        assert {"div", _, [{"div", _, _} = first, {"div", _, _} = second]} = app_node(html)
        assert attr(first, "id") == "lvn-screen"
        assert attr(second, "id") == "lvn-announcer"
        assert attr(second, "style") == nil
      end
    end

    test "the screen renders the same widgets as without a transition (1.3.1, 4.1.2)",
         %{conn: conn} do
      plain = mount_view(conn)
      send(plain.pid, {:push_screen, :details})
      expected = screen_body(plain)

      for transition <- @all_transitions do
        view = mount_transition(conn)
        send(view.pid, {:push_screen, :details, [transition: transition]})
        assert screen_body(view) == expected, inspect(transition)

        assert_widget(view, id: "back", role: :button, name: "Back", state: [disabled: false])
        assert_widget(view, id: "details-count", role: :text, name: "Count: 0")
        assert_accessible(view)
        assert only_container_tabindex?(render(view))
      end
    end

    test "the back hotkey keeps its aria-keyshortcuts with a transition (2.1.4)", %{conn: conn} do
      view = conn |> mount_transition() |> tap("open")
      {attrs, _node} = view |> render() |> button("back")
      assert {"aria-keyshortcuts", "Alt+Shift+ArrowLeft"} in attrs
    end

    test "two widget events in a row are both applied: input is not blocked (2.1.1)",
         %{conn: conn} do
      view = mount_transition(conn)

      # The second event follows the navigation at once, as a key pressed
      # during the animation would.
      view |> tap("open") |> tap("details-inc")

      assert current(view).name == :details
      assert_widget(view, id: "details-count", text: "Count: 1")
      # The non-navigating event keeps the transition of the navigation.
      assert screen_class(view) == "lvn-screen lvn-transition lvn-transition--slide-left"
      assert nav(view) == "1"
    end

    test "focus data is unchanged by a transition: back still names the opener (2.4.3)",
         %{conn: conn} do
      view = conn |> mount_transition() |> tap("open") |> tap("back")
      assert focus_attr(view) == "open"
      assert nav(view) == "2"
      assert announced(view) == "Home"
    end
  end
end
