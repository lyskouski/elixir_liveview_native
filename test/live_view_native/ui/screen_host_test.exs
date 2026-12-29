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

  defp ids(view) do
    view
    |> render()
    |> app_node()
    |> Floki.children()
    |> Floki.find("[id]")
    |> Enum.flat_map(&Floki.attribute(&1, "id"))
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
                   ~r/got the unknown option :title, allowed options are: \[:screens, :widgets\]/,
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

    test "native buttons and no tabindex, so Tab reaches every control (2.1.1, 2.1.2)",
         %{conn: conn} do
      view = mount_view(conn)
      html = render(view)
      {attrs, _} = button(html, "open")
      assert {"type", "button"} in attrs
      assert html |> app_node() |> Floki.find("[tabindex]") == []

      tap(view, "open")
      html = render(view)

      for id <- ["details-inc", "back"] do
        {attrs, _} = button(html, id)
        assert {"type", "button"} in attrs
      end

      assert html |> app_node() |> Floki.find("[tabindex]") == []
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

    test "the known focus and announcement gap is documented (2.4.3, 4.1.3)" do
      {:docs_v1, _, _, _, %{"en" => moduledoc}, _, _} = Code.fetch_docs(ScreenHost)
      assert moduledoc =~ "focus is not moved"
      assert moduledoc =~ "R-063"

      adr = File.read!(Path.expand("../../../docs/adr/R-014.md", __DIR__))
      assert adr =~ "Known gap: focus and announcement on a switch (2.4.3, 4.1.3)"
      assert adr =~ "R-063"
    end
  end
end
