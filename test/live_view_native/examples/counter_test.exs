defmodule LiveViewNative.Examples.CounterTest do
  # Tests the LiveView of examples/counter (R-011, docs/adr/R-011.md). Only
  # `CounterWeb.CounterLive` is compiled into the library's test build; it is
  # served by the shared test endpoint at /examples/counter.
  use ExUnit.Case, async: true
  use LiveViewNative.UI.Test

  import ExUnit.CaptureLog
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias LiveViewNative.UI.Action.{Hotkey, Keymap}

  @endpoint LiveViewNativeTest.Endpoint
  @path "/examples/counter"
  @minus "\u2212"

  setup do
    conn =
      build_conn()
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.put_req_header("accept", "text/html")

    {:ok, conn: conn}
  end

  # Helpers

  defp mount_view(conn) do
    {:ok, view, _html} = live(conn, @path)
    view
  end

  defp app_node(html) do
    {:ok, doc} = Floki.parse_document(html)
    assert [node] = Floki.find(doc, "div.lvn-app")
    node
  end

  defp button(html, id) do
    assert [{"button", attrs, _} = node] = html |> app_node() |> Floki.find("button##{id}")
    {attrs, node}
  end

  defp hotkey_params(widget, hotkey) do
    %{"lvn_widget" => widget, "lvn_event" => "on_press", "lvn_hotkey" => hotkey}
  end

  describe "behaviour" do
    test "mounts with Count: 0", %{conn: conn} do
      conn |> mount_view() |> assert_widget(id: "count", text: "Count: 0")
    end

    test "+ increments the label", %{conn: conn} do
      view = mount_view(conn)
      view |> tap("inc") |> assert_widget(id: "count", text: "Count: 1")
      view |> tap("inc") |> assert_widget(id: "count", text: "Count: 2")
    end

    test "− decrements the label below zero", %{conn: conn} do
      conn |> mount_view() |> tap("dec") |> assert_widget(id: "count", text: "Count: -1")
    end

    test "the HTML sent to the browser changes", %{conn: conn} do
      view = conn |> mount_view() |> tap("inc")
      assert render(view) =~ "Count: 1"
    end

    test "Alt+ArrowUp on + increments; a hotkey that is not the button's is rejected",
         %{conn: conn} do
      view = mount_view(conn)

      render_hook(view, "inc", hotkey_params("inc", "Alt+ArrowUp"))
      assert_widget(view, id: "count", text: "Count: 1")

      log =
        capture_log([level: :warning], fn ->
          render_hook(view, "inc", hotkey_params("inc", "Alt+ArrowDown"))
        end)

      assert log =~ ":stale_hotkey"
      assert Process.alive?(view.pid)
      assert_widget(view, id: "count", text: "Count: 1")
    end

    test "Alt+ArrowDown on − decrements", %{conn: conn} do
      view = mount_view(conn)
      render_hook(view, "dec", hotkey_params("dec", "Alt+ArrowDown"))
      assert_widget(view, id: "count", text: "Count: -1")
    end
  end

  describe "accessibility" do
    test "role, name and state (1.3.1, 4.1.2, 2.5.3)", %{conn: conn} do
      view = mount_view(conn)
      assert_widget(view, id: "inc", role: :button, name: "+", state: [disabled: false])
      assert_widget(view, id: "dec", role: :button, name: @minus, state: [disabled: false])
      assert_widget(view, id: "count", role: :text, name: "Count: 0")
    end

    test "the minus label is U+2212, not a hyphen-minus", %{conn: conn} do
      {attrs, node} = conn |> mount_view() |> render() |> button("dec")
      assert {"aria-keyshortcuts", "Alt+ArrowDown"} in attrs

      text = node |> Floki.children() |> Enum.filter(&is_binary/1) |> Enum.join() |> String.trim()
      assert text == @minus
      refute text =~ "-"
    end

    test "the new value is readable (1.3.1, 4.1.2)", %{conn: conn} do
      conn |> mount_view() |> tap("inc") |> assert_widget(id: "count", name: "Count: 1")
    end

    test "the whole tree is accessible before and after a press", %{conn: conn} do
      conn |> mount_view() |> assert_accessible() |> tap("inc") |> assert_accessible()
    end

    test "native buttons, no tabindex (2.1.1, 2.1.2)", %{conn: conn} do
      html = conn |> mount_view() |> render()

      for id <- ["dec", "inc"] do
        {attrs, _node} = button(html, id)
        assert {"type", "button"} in attrs
      end

      # The wrapper itself is included in the search.
      assert html |> app_node() |> Floki.find("[tabindex]") == []
    end

    test "focus order is count, −, + (2.4.3)", %{conn: conn} do
      ids =
        conn
        |> mount_view()
        |> render()
        |> app_node()
        |> Floki.children()
        |> Floki.find("[id]")
        |> Enum.flat_map(&Floki.attribute(&1, "id"))

      assert ids == ["count", "dec", "inc"]
    end

    test "the pressed button keeps its id, so focus stays (2.4.3)", %{conn: conn} do
      view = mount_view(conn)
      {before, _} = view |> render() |> button("inc")

      tap(view, "inc")
      {after_press, _} = view |> render() |> button("inc")
      assert {"id", "inc"} in after_press
      assert after_press == before
    end

    test "hotkeys are shown and exposed (2.1.4)", %{conn: conn} do
      html = conn |> mount_view() |> render()

      assert {"div", wrapper_attrs, _} = app_node(html)
      assert {"class", "lvn-app"} in wrapper_attrs
      assert {"id", "lvn-app"} in wrapper_attrs
      assert {"phx-hook", "LvnHotkeys"} in wrapper_attrs

      for {id, aria} <- [{"inc", "Alt+ArrowUp"}, {"dec", "Alt+ArrowDown"}] do
        {attrs, node} = button(html, id)
        assert {"aria-keyshortcuts", aria} in attrs
        assert [{"kbd", kbd_attrs, _}] = Floki.find(node, "kbd.lvn-hotkey")
        assert {"aria-hidden", "true"} in kbd_attrs
      end
    end

    test "a hotkey can be turned off (2.1.4)", %{conn: conn} do
      view = mount_view(conn)
      send(view.pid, {:disable_hotkey, :increment})

      {attrs, node} = view |> render() |> button("inc")
      refute List.keymember?(attrs, "aria-keyshortcuts", 0)
      assert Floki.find(node, "kbd.lvn-hotkey") == []

      {dec_attrs, _} = view |> render() |> button("dec")
      assert {"aria-keyshortcuts", "Alt+ArrowDown"} in dec_attrs
    end

    test "a hotkey can be remapped (2.1.4)", %{conn: conn} do
      view = mount_view(conn)
      send(view.pid, {:remap_hotkey, :increment, "Alt+Shift+ArrowUp"})

      {attrs, node} = view |> render() |> button("inc")
      assert {"aria-keyshortcuts", "Alt+Shift+ArrowUp"} in attrs
      assert [_] = Floki.find(node, "kbd.lvn-hotkey")

      render_hook(view, "inc", hotkey_params("inc", "Alt+Shift+ArrowUp"))
      assert_widget(view, id: "count", text: "Count: 1")
    end

    test "an invalid remap keeps the old hotkey and the view alive", %{conn: conn} do
      view = mount_view(conn)

      log =
        capture_log([level: :warning], fn ->
          send(view.pid, {:remap_hotkey, :increment, "Tab"})
          render(view)
        end)

      assert log =~ "Counter keymap not changed"
      assert Process.alive?(view.pid)
      {attrs, _} = view |> render() |> button("inc")
      assert {"aria-keyshortcuts", "Alt+ArrowUp"} in attrs
    end

    test "no single-character hotkey (2.1.4)" do
      {:ok, socket} = CounterWeb.CounterLive.mount(%{}, %{}, %Phoenix.LiveView.Socket{})
      keymap = CounterWeb.CounterLive.keymap(socket.assigns)
      ids = keymap |> Keymap.actions() |> Enum.map(& &1.id)

      assert Enum.sort(ids) == [:decrement, :increment]

      for id <- ids do
        hotkey = Keymap.hotkey(keymap, id, :web)
        assert hotkey.modifiers != []
        refute Hotkey.single_character?(hotkey)
      end
    end

    test "page title (2.4.2)", %{conn: conn} do
      body =
        conn
        |> Phoenix.Controller.put_root_layout(html: {LiveViewNativeTest.UI.Layouts, :root})
        |> get(@path)
        |> html_response(200)

      assert body =~ ~r/<title>[^<]*Counter/
    end

    test "colour is not the only signal and the app adds no inline style (1.4.1)",
         %{conn: conn} do
      html = conn |> mount_view() |> render()
      assert html |> app_node() |> Floki.find("[style]") == []
    end
  end
end
