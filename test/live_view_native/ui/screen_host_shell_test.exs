defmodule LiveViewNative.UI.ScreenHostShellTest do
  # The app structure widgets in a host (docs/adr/R-030.md), through
  # `LiveViewNativeTest.UI.ShellHostLive` at /ui/shell: a shell screen whose
  # TabBar, BottomNavigationBar and Drawer drive the :sections child manager.
  use ExUnit.Case, async: true
  use LiveViewNative.UI.Test

  import ExUnit.CaptureLog
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias LiveViewNative.UI.{ScreenHost, ScreenManager}

  @endpoint LiveViewNativeTest.Endpoint
  @path "/ui/shell"

  setup do
    conn =
      build_conn()
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.put_req_header("accept", "text/html")
      |> Phoenix.Controller.put_root_layout(html: {LiveViewNativeTest.UI.Layouts, :root})

    {:ok, view, _html} = live(conn, @path)
    {:ok, view: view}
  end

  # Helpers

  defp assigns(view), do: :sys.get_state(view.pid).socket.assigns

  defp sections(view) do
    view
    |> assigns()
    |> ScreenHost.manager()
    |> Map.fetch!(:screens)
    |> Map.fetch!(:settings)
    |> Map.fetch!(:assigns)
    |> Map.fetch!(:sections)
  end

  defp section(view), do: ScreenManager.current(sections(view)).name

  defp doc(view) do
    {:ok, doc} = Floki.parse_document(render(view))
    doc
  end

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

  defp focus_attr(view), do: view |> one("#lvn-screen") |> attr("data-lvn-focus")
  defp announced(view), do: view |> one("#lvn-announcer") |> Floki.text()

  defp selected_tabs(view) do
    view |> doc() |> Floki.find(~s([role="tab"][aria-selected="true"])) |> ids()
  end

  defp current_items(view),
    do: view |> doc() |> Floki.find(~s([aria-current="page"])) |> Enum.map(&attr(&1, "value"))

  defp ids(nodes), do: Enum.flat_map(nodes, &Floki.attribute(&1, "id"))

  defp hotkey(value, key) do
    %{
      "lvn_widget" => "tabs",
      "lvn_event" => "on_select",
      "value" => value,
      "lvn_hotkey" => key
    }
  end

  describe "on mount" do
    test "Profile is the current section, its tab is selected and nothing is focused", %{
      view: view
    } do
      assert section(view) == :profile
      assert page_title(view) == "Profile – Settings"
      assert selected_tabs(view) == ["tab-profile"]
      assert focus_attr(view) == nil
      assert Floki.find(doc(view), "#drawer") == []
      assert_accessible(view)
    end

    test "the page has one main landmark, one banner with an h1, and the shell order", %{
      view: view
    } do
      doc = doc(view)
      assert [_] = Floki.find(doc, "main")
      assert [header] = Floki.find(doc, "header.lvn-app-bar")
      assert header |> Floki.find("h1") |> Floki.text() == "Settings"

      classes =
        doc
        |> Floki.find(".lvn-scaffold > *")
        |> Enum.map(&(&1 |> attr("class") |> String.split() |> hd()))

      assert classes == ["lvn-app-bar", "lvn-scaffold__body", "lvn-bottom-nav"]
    end
  end

  describe "TabBar" do
    test "select_item/3 switches the section, keeps focus on the tab and announces it", %{
      view: view
    } do
      select_item(view, "tabs", "security")

      assert section(view) == :security
      assert selected_tabs(view) == ["tab-security"]

      assert_widget(view,
        id: "tab-security",
        role: :tab,
        name: "Security",
        state: [selected: true]
      )

      assert_widget(view, id: "tab-profile", state: [selected: false])
      assert_widget(view, id: "tab-notifications", state: [selected: false, disabled: true])
      assert focus_attr(view) == "tab-security"
      assert announced(view) =~ "Security"
      assert page_title(view) == "Security – Settings"

      panel = one(view, "#section")
      assert attr(panel, "role") == "tabpanel"
      assert attr(panel, "aria-labelledby") == "tab-security"
      assert_accessible(view)
    end

    test "selecting the selected tab again does not navigate", %{view: view} do
      before = ScreenManager.navigations(sections(view))
      select_item(view, "tabs", "profile")
      assert ScreenManager.navigations(sections(view)) == before
      assert section(view) == :profile
    end

    test "select_item/3 fails without sending for a disabled or an unknown item", %{view: view} do
      assert_raise ExUnit.AssertionError, ~r/is disabled/, fn ->
        select_item(view, "tabs", "notifications")
      end

      assert_raise ExUnit.AssertionError, ~r/has no item/, fn ->
        select_item(view, "tabs", "billing")
      end

      assert section(view) == :profile
    end
  end

  describe "forged selections" do
    test "an unknown or a disabled value is rejected and the manager is unchanged", %{
      view: view
    } do
      before = sections(view)

      for value <- ["billing", "notifications", "", "PROFILE"] do
        log =
          capture_log(fn ->
            render_hook(view, "pick", %{
              "lvn_widget" => "tabs",
              "lvn_event" => "on_select",
              "value" => value
            })
          end)

        assert log =~ "ignored a widget event"
      end

      for bar <- ["bottom", "drawer"] do
        log =
          capture_log(fn ->
            render_hook(view, "pick", %{
              "lvn_widget" => bar,
              "lvn_event" => "on_select",
              "value" => "notifications"
            })
          end)

        assert log =~ "ignored a widget event"
      end

      assert sections(view) == before
      assert section(view) == :profile
    end
  end

  describe "BottomNavigationBar" do
    test "select_item/3 switches the section and only that item is current", %{view: view} do
      assert current_items(view) == ["profile"]
      select_item(view, "bottom", "security")

      assert section(view) == :security
      assert current_items(view) == ["security"]
      assert attr(one(view, "#bn-security"), "aria-current") == "page"
      assert attr(one(view, "#bn-profile"), "aria-current") == nil
      assert focus_attr(view) == "bn-security"
      assert_widget(view, id: "bn-security", role: :button, state: [current: true])
      assert_widget(view, id: "bn-profile", state: [current: false])
    end
  end

  describe "Drawer" do
    test "the opener opens it and the opener reports the expanded state", %{view: view} do
      menu = one(view, "#menu")
      assert attr(menu, "aria-expanded") == "false"
      assert attr(menu, "aria-controls") == nil

      tap(view, "menu")

      menu = one(view, "#menu")
      assert attr(menu, "aria-expanded") == "true"
      assert attr(menu, "aria-controls") == "drawer"
      drawer = one(view, "nav#drawer")
      assert attr(drawer, "aria-label") == "Menu"
      assert attr(drawer, "phx-hook") == "LvnDrawer"
      assert attr(drawer, "data-lvn-opener") == "menu"

      # Two navigation landmarks with distinct names: the drawer and the bar.
      assert doc(view) |> Floki.find("nav") |> Enum.map(&attr(&1, "aria-label")) ==
               ["Menu", "Main"]

      assert_accessible(view)
    end

    test "the close button sends on_close and the closed drawer leaves the DOM", %{view: view} do
      tap(view, "menu")
      assert [_] = Floki.find(doc(view), "#drawer")

      view |> element("#drawer .lvn-drawer__close") |> render_click()

      assert Floki.find(doc(view), "#drawer") == []
      assert attr(one(view, "#menu"), "aria-expanded") == "false"
      assert section(view) == :profile
    end

    test "select_item/3 switches the section, closes it and focus goes to the opener", %{
      view: view
    } do
      tap(view, "menu")
      assert current_items(view) == ["profile", "profile"]

      select_item(view, "drawer", "security")

      assert section(view) == :security
      assert Floki.find(doc(view), "#drawer") == []
      assert current_items(view) == ["security"]
      assert focus_attr(view) == "menu"
      assert page_title(view) == "Security – Settings"
    end

    test "the open drawer marks exactly one current item", %{view: view} do
      select_item(view, "tabs", "security")
      tap(view, "menu")

      drawer_current =
        view |> one("#drawer") |> Floki.find(~s([aria-current="page"])) |> ids()

      assert drawer_current == ["nav-security"]
    end
  end

  describe "hotkeys" do
    test "the tab shows its hotkey and the hotkey message selects like select_item/3", %{
      view: view
    } do
      tab = one(view, "#tab-security")
      assert attr(tab, "aria-keyshortcuts") == "Alt+2"
      assert tab |> Floki.find("kbd.lvn-hotkey") |> Floki.text() =~ "2"

      render_hook(view, "pick", hotkey("security", "Alt+2"))

      assert section(view) == :security
      assert selected_tabs(view) == ["tab-security"]
      assert focus_attr(view) == "tab-security"
      assert page_title(view) == "Security – Settings"
    end

    test "a NavigationItem's hotkey selects like select_item/3 on its bar", %{view: view} do
      item = one(view, "#bn-profile")
      assert attr(item, "aria-keyshortcuts") == "Alt+1"
      assert item |> Floki.find("kbd.lvn-hotkey") |> Floki.text() =~ "1"

      select_item(view, "tabs", "security")
      assert section(view) == :security

      render_hook(view, "pick", %{
        "lvn_widget" => "bottom",
        "lvn_event" => "on_select",
        "value" => "profile",
        "lvn_hotkey" => "Alt+1"
      })

      assert section(view) == :profile
      assert current_items(view) == ["profile"]
      assert focus_attr(view) == "bn-profile"
      assert page_title(view) == "Profile – Settings"

      # The claimed key must be the item's, on the item the value names.
      for {value, key} <- [{"security", "Alt+1"}, {"profile", "Alt+2"}] do
        log =
          capture_log(fn ->
            render_hook(view, "pick", %{
              "lvn_widget" => "bottom",
              "lvn_event" => "on_select",
              "value" => value,
              "lvn_hotkey" => key
            })
          end)

        assert log =~ "ignored a widget event"
      end

      assert section(view) == :profile
    end

    test "a hotkey claimed for an item without the action, or with a wrong key, is rejected",
         %{view: view} do
      for params <- [hotkey("profile", "Alt+2"), hotkey("security", "Alt+3")] do
        log = capture_log(fn -> render_hook(view, "pick", params) end)
        assert log =~ "ignored a widget event"
      end

      assert section(view) == :profile
    end

    test "a remap changes the hotkey and the old one is rejected", %{view: view} do
      send(view.pid, {:remap, :security, "Alt+3"})
      assert attr(one(view, "#tab-security"), "aria-keyshortcuts") == "Alt+3"

      log = capture_log(fn -> render_hook(view, "pick", hotkey("security", "Alt+2")) end)
      assert log =~ "ignored a widget event"
      assert section(view) == :profile

      render_hook(view, "pick", hotkey("security", "Alt+3"))
      assert section(view) == :security
    end

    test "turning the hotkey off removes it and rejects the message", %{view: view} do
      send(view.pid, {:disable_hotkey, :security})
      tab = one(view, "#tab-security")
      assert attr(tab, "aria-keyshortcuts") == nil
      assert Floki.find(tab, "kbd") == []

      log = capture_log(fn -> render_hook(view, "pick", hotkey("security", "Alt+2")) end)
      assert log =~ "ignored a widget event"
      assert section(view) == :profile
    end

    test "a disabled action disables its item and rejects its hotkey", %{view: view} do
      send(view.pid, {:set_enabled, :security, false})
      tab = one(view, "#tab-security")
      assert Floki.attribute(tab, "disabled") != []

      log = capture_log(fn -> render_hook(view, "pick", hotkey("security", "Alt+2")) end)
      assert log =~ "ignored a widget event"
      assert section(view) == :profile

      assert_raise ExUnit.AssertionError, ~r/is disabled/, fn ->
        select_item(view, "tabs", "security")
      end
    end
  end

  describe "platform neutrality" do
    test "the shell screens hold no platform code" do
      source = File.read!("test/support/ui_shell_screens.ex")
      refute source =~ ~r/HTML|phx-|<div|SwiftUI|Jetpack/
    end
  end
end
