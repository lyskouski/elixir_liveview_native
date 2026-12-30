defmodule LiveViewNative.UI.ScreenHostNestedTest do
  # Nested screen managers in a host (docs/adr/R-018.md), through
  # `LiveViewNativeTest.UI.NestedHostLive` at /ui/nested and
  # `LiveViewNativeTest.UI.NestedRoutedHostLive` at /ui/nested-routed.
  use ExUnit.Case, async: true
  use LiveViewNative.UI.Test

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias LiveViewNative.UI.{ScreenHost, ScreenManager}

  @endpoint LiveViewNativeTest.Endpoint
  @path "/ui/nested"
  @routed "/ui/nested-routed"

  @home_ids ~w(home-title open-settings)
  @settings_ids ~w(settings-title tab-profile tab-security settings-back)
  @profile_ids ~w(profile-title)
  @security_ids ~w(security-title)
  @overview_ids ~w(overview-title open-password overview-back)
  @password_ids ~w(password-title password-back)

  @hotkey "Alt+Shift+ArrowLeft"

  setup do
    conn =
      build_conn()
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.put_req_header("accept", "text/html")
      |> Phoenix.Controller.put_root_layout(html: {LiveViewNativeTest.UI.Layouts, :root})

    {:ok, conn: conn}
  end

  # Helpers

  defp mount_view(conn, path \\ @path) do
    {:ok, view, _html} = live(conn, path)
    view
  end

  defp assigns(view), do: :sys.get_state(view.pid).socket.assigns
  defp manager(view), do: view |> assigns() |> ScreenHost.manager()

  defp app_node(html) do
    {:ok, doc} = Floki.parse_document(html)
    assert [node] = Floki.find(doc, "div.lvn-app")
    node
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

  defp nav(view),
    do: view |> render() |> screen_node() |> attr("data-lvn-nav") |> String.to_integer()

  defp focus_attr(view), do: view |> render() |> screen_node() |> attr("data-lvn-focus")
  defp announced(view), do: view |> render() |> announcer_node() |> Floki.text()
  defp screen_class(view), do: view |> render() |> screen_node() |> attr("class")
  defp screen_style(view), do: view |> render() |> screen_node() |> attr("style")

  # The ids inside #lvn-screen, in document order.
  defp ids(view) do
    view
    |> render()
    |> screen_node()
    |> Floki.children()
    |> Floki.find("[id]")
    |> Enum.flat_map(&Floki.attribute(&1, "id"))
  end

  # Hidden subtrees, except the decorative hotkey hint that
  # `LiveViewNative.UI.HTMLRenderer` puts in a button with an `action`
  # (`<kbd class="lvn-hotkey" aria-hidden="true">`; the hotkey is exposed
  # with `aria-keyshortcuts` instead).
  defp hidden_nodes(view) do
    view
    |> render()
    |> app_node()
    |> Floki.find("[hidden], [aria-hidden], [inert]")
    |> Enum.reject(&match?({"kbd", _, _}, &1))
  end

  defp hotkey_params(id) do
    %{"lvn_widget" => id, "lvn_event" => "on_press", "lvn_hotkey" => @hotkey}
  end

  defp histories(view) do
    manager = manager(view)
    settings = Map.fetch!(manager.screens, :settings)
    tabs = settings.assigns.tabs
    flow = Map.fetch!(tabs.screens, :security).assigns.flow

    {ScreenManager.history(manager), ScreenManager.history(tabs), ScreenManager.history(flow),
     ScreenManager.current(flow).name}
  end

  defp refute_patch(view) do
    {ref, _topic, _} = view.proxy
    refute_receive {^ref, {:patch, _, _}}, 100
  end

  # Taps open-settings, tab-security and open-password, checking `check`
  # after every step.
  defp walk(view, check) do
    for id <- ~w(open-settings tab-security open-password) do
      tap(view, id)
      check.(id)
    end

    view
  end

  describe "rendering" do
    test "only the active chain is in the DOM, with nothing hidden (1.3.1, 2.4.3)", %{conn: conn} do
      view = mount_view(conn)
      assert ids(view) == @home_ids

      tap(view, "open-settings")
      assert ids(view) == @settings_ids ++ @profile_ids

      tap(view, "tab-security")
      assert ids(view) == @settings_ids ++ @security_ids ++ @overview_ids

      tap(view, "open-password")
      shown = ids(view)
      assert shown == @settings_ids ++ @security_ids ++ @password_ids

      for id <- @home_ids ++ @profile_ids ++ @overview_ids do
        refute id in shown
      end

      assert hidden_nodes(view) == []
      assert view |> render() |> screen_node() |> attr("data-lvn-screen") == "settings"
    end

    test "tab order is the pre-order of the composed tree, with no positive tabindex (2.1.1, 2.4.3)",
         %{conn: conn} do
      view = conn |> mount_view() |> tap("open-settings") |> tap("tab-security")
      shown = ids(view)
      index = &Enum.find_index(shown, fn id -> id == &1 end)

      assert index.("settings-title") < index.("tab-profile")
      assert index.("tab-profile") < index.("tab-security")
      assert index.("tab-security") < index.("settings-back")
      assert index.("settings-back") < index.("security-title")
      assert index.("security-title") < index.("overview-title")
      assert index.("overview-title") < index.("open-password")

      tabindexes =
        view
        |> render()
        |> app_node()
        |> Floki.find("[tabindex]")
        |> Enum.map(&(&1 |> attr("tabindex") |> String.to_integer()))

      assert Enum.all?(tabindexes, &(&1 <= 0))
    end
  end

  describe "accessibility" do
    test "assert_accessible/1 passes and every button keeps its role and name (1.3.1, 4.1.2)",
         %{conn: conn} do
      view = mount_view(conn)
      assert_accessible(view)
      assert_widget(view, id: "open-settings", role: :button, name: "Settings")

      # Every button of every nested screen, with its accessible name.
      names = %{
        "open-settings" => "Settings",
        "tab-profile" => "Profile",
        "tab-security" => "Security",
        "settings-back" => "Back to home",
        "open-password" => "Change password",
        "overview-back" => "Back",
        "password-back" => "Back"
      }

      check_buttons = fn ->
        shown = for id <- ids(view), Map.has_key?(names, id), do: id
        assert shown != []

        for id <- shown do
          assert_widget(view, id: id, role: :button, name: Map.fetch!(names, id))
        end

        shown
      end

      walk(view, fn _step ->
        assert_accessible(view)
        check_buttons.()
      end)

      assert "password-back" in check_buttons.()

      tap(view, "password-back")
      assert_accessible(view)
      shown = check_buttons.()
      assert "open-password" in shown
      assert "overview-back" in shown
    end

    test "data-lvn-nav goes up by one per nested navigation and not otherwise (2.4.3)",
         %{conn: conn} do
      view = conn |> mount_view() |> tap("open-settings")
      assert nav(view) == 1

      tap(view, "tab-security")
      assert nav(view) == 2

      # The current tab again: no navigation.
      tap(view, "tab-security")
      assert nav(view) == 2

      tap(view, "open-password")
      assert nav(view) == 3

      tap(view, "password-back")
      assert nav(view) == 4

      # "Back" on the empty :flow history does nothing.
      tap(view, "overview-back")
      assert nav(view) == 4
    end

    test "focus follows the nested navigation (2.4.3)", %{conn: conn} do
      view = conn |> mount_view() |> tap("open-settings")
      assert focus_attr(view) == nil

      tap(view, "tab-security")
      assert focus_attr(view) == "tab-security"

      tap(view, "open-password")
      assert focus_attr(view) == nil

      tap(view, "password-back")
      assert focus_attr(view) == "open-password"

      # An outer pop keeps the R-063 rule: the opener of :settings.
      tap(view, "settings-back")
      assert focus_attr(view) == "open-settings"
    end

    test "the live region announces the innermost title (4.1.3)", %{conn: conn} do
      view = mount_view(conn)
      announcer = view |> render() |> announcer_node()
      assert attr(announcer, "role") == "status"
      assert attr(announcer, "aria-live") == "polite"
      assert attr(announcer, "aria-atomic") == "true"
      assert announced(view) == ""

      expected = %{
        "open-settings" => "Profile",
        # :security shows :overview, the innermost screen.
        "tab-security" => "Overview",
        "open-password" => "Password"
      }

      walk(view, fn step -> assert announced(view) == Map.fetch!(expected, step) end)

      tap(view, "password-back")
      assert announced(view) == "Overview"

      announcer = view |> render() |> announcer_node()
      assert attr(announcer, "role") == "status"
      assert attr(announcer, "aria-live") == "polite"
      assert attr(announcer, "aria-atomic") == "true"
    end

    test "the page title lists the active chain, innermost first (2.4.2)", %{conn: conn} do
      body = conn |> get(@path) |> html_response(200)
      assert body =~ "<title>Home</title>"

      view = mount_view(conn)
      assert page_title(view) == "Home"

      expected = %{
        "open-settings" => "Profile – Settings",
        "tab-security" => "Overview – Security – Settings",
        "open-password" => "Password – Security – Settings"
      }

      walk(view, fn step ->
        assert page_title(view) == Map.fetch!(expected, step)
        assert assigns(view).page_title == Map.fetch!(expected, step)
      end)

      tap(view, "password-back")
      assert page_title(view) == "Overview – Security – Settings"

      tap(view, "settings-back")
      assert page_title(view) == "Home"
    end

    test "the back hotkey pops :flow like a click and is harmless on an empty history (2.1.1, 2.1.4)",
         %{conn: conn} do
      view = walk(mount_view(conn), fn _ -> :ok end)
      assert {[:home], [], [:overview], :password} = histories(view)
      before_nav = nav(view)

      render_hook(view, "back", hotkey_params("password-back"))
      assert {[:home], [], [], :overview} = histories(view)
      assert nav(view) == before_nav + 1
      assert focus_attr(view) == "open-password"
      assert announced(view) == "Overview"

      before = histories(view)
      render_hook(view, "back", hotkey_params("overview-back"))
      assert Process.alive?(view.pid)
      assert histories(view) == before
      assert nav(view) == before_nav + 1

      assert Map.fetch!(manager(view).screens, :settings).assigns.tabs.screens.security.assigns.flow
             |> ScreenManager.current()
             |> Map.fetch!(:assigns)
             |> Map.fetch!(:backs) == 1
    end

    test "no new key handler is added (2.1.1)" do
      js = File.read!(Path.expand("../../../priv/static/live_view_native_ui.js", __DIR__))

      # The window-level LvnHotkeys handler, plus the two element-level
      # handlers of the app structure hooks LvnTabs and LvnDrawer
      # (docs/adr/R-030.md, D8), plus the Escape handler of the overlay hook
      # LvnSnackbar (docs/adr/R-031.md, D8; LvnDialog uses `cancel` and
      # LvnTooltip registers through its listener list). Nested managers
      # add none.
      assert length(String.split(js, ~s[addEventListener("keydown"])) - 1 == 4
      assert length(String.split(js, ~s[window.addEventListener("keydown"])) - 1 == 1
      assert length(String.split(js, ~s[this.el.addEventListener("keydown"])) - 1 == 3
    end

    test "the moduledocs describe nested managers" do
      for module <- [ScreenHost, ScreenManager, LiveViewNative.UI.Screen] do
        {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(module)
        assert doc =~ "## Nested managers", "#{inspect(module)} has no Nested managers section"
      end
    end
  end

  describe "routed host" do
    test "a nested navigation pushes no patch and renders no transition (2.3.3)", %{conn: conn} do
      view = mount_view(conn, @routed)

      tap(view, "open-settings")
      assert_patch(view, @routed <> "/settings")
      assert screen_class(view) =~ "lvn-transition"
      assert screen_style(view) =~ "--lvn-transition-duration"

      for id <- ~w(tab-security open-password password-back) do
        tap(view, id)
        refute_patch(view)
        assert screen_class(view) == "lvn-screen"
        assert screen_style(view) == nil
      end

      assert page_title(view) == "Overview – Security – Settings"

      tap(view, "settings-back")
      assert_patch(view, @routed)
      assert screen_class(view) =~ "lvn-transition"
    end
  end
end
