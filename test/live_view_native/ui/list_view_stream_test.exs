defmodule LiveViewNative.UI.ListViewStreamTest do
  # A stream-mode ListView in a real LiveView (docs/adr/R-022.md, D4):
  # inserts, deletes, resets and updates reach the page through LiveView
  # streams, and the server keeps no list of the items. Not async: the
  # LiveViews run under the shared test endpoint.
  use ExUnit.Case, async: false
  use LiveViewNative.UI.Test

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias LiveViewNative.UI.{Event, HTMLRenderer, Widget}
  alias LiveViewNative.UI.App.RenderError
  alias LiveViewNativeTest.UI.StreamListLive

  @endpoint LiveViewNativeTest.Endpoint

  setup do
    conn =
      build_conn()
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.put_req_header("accept", "text/html")

    {:ok, conn: conn}
  end

  defp note(id, title), do: StreamListLive.note(id, title)

  # The `<ul id="notes">` element of the rendered page.
  defp list_node(html) do
    {:ok, doc} = Floki.parse_document(html)
    assert [node] = Floki.find(doc, "ul#notes")
    node
  end

  defp item_ids(html), do: html |> list_node() |> Floki.find("li") |> Enum.map(&id/1)

  defp item_texts(html),
    do: html |> list_node() |> Floki.find("li") |> Enum.map(&Floki.text/1)

  defp id(node), do: node |> Floki.attribute("id") |> List.first()

  # The LiveView's stream after every message sent before was handled.
  defp server_stream(view), do: :sys.get_state(view.pid).socket.assigns.streams.notes

  defp unwrap(%Plug.Conn.WrapperError{reason: reason}), do: unwrap(reason)
  defp unwrap(exception), do: exception

  defp mount_error(conn, path) do
    try do
      live(conn, path)
      flunk("expected the mount to raise")
    rescue
      e -> unwrap(e)
    end
  end

  describe "render" do
    test "two stream items are <li>s in a phx-update=stream container with the list id",
         %{conn: conn} do
      {:ok, _view, html} = live(conn, "/ui/list-stream")

      list = list_node(html)
      assert Floki.attribute(list, "phx-update") == ["stream"]
      assert Floki.attribute(list, "id") == ["notes"]
      assert item_ids(html) == ["notes-1", "notes-2"]
      assert item_texts(html) == ["Milk", "Bread"]

      for li <- Floki.find(list, "li") do
        assert Floki.attribute(li, "class") == ["lvn-list-view__item"]
      end
    end

    test "the list keeps the HTMLRenderer attributes and the rest of the tree is unchanged",
         %{conn: conn} do
      {:ok, _view, html} = live(conn, "/ui/list-stream")

      {:ok, state} = HTMLRenderer.render(StreamListLive.widget_tree(%{}), [])

      # The disconnected-free HTML of the renderer has an empty list, which
      # App fills with the stream items.
      expected_empty = HTMLRenderer.html(state)
      assert expected_empty =~ ~s(phx-update="stream"></ul>)

      {:ok, doc} = Floki.parse_document(html)
      [app] = Floki.find(doc, "div.lvn-app")

      emptied =
        Floki.traverse_and_update(app, fn
          {"ul", attrs, items} ->
            if {"id", "notes"} in attrs, do: {"ul", attrs, []}, else: {"ul", attrs, items}

          other ->
            other
        end)

      {"div", _attrs, children} = emptied
      assert Floki.raw_html(children) == Floki.raw_html(Floki.parse_fragment!(expected_empty))
    end

    test "each item is a select button named by its text, with the item id as value",
         %{conn: conn} do
      {:ok, _view, html} = live(conn, "/ui/list-stream")

      # The LiveView client adds `data-phx-stream` to each stream item, so
      # the item's inner HTML is compared.
      [first | _] = html |> list_node() |> Floki.find("li")
      assert id(first) == "notes-1"

      assert Floki.raw_html(elem(first, 2)) ==
               ~s(<button class="lvn-list-view__select" type="button" value="notes-1" phx-click="open" phx-value-lvn_widget="notes" phx-value-lvn_event="on_select"><span class="lvn-text">Milk</span></button>)

      # The id of the item's own root is dropped, so no id appears twice.
      refute html =~ ~s(id="ignored")
    end

    test "the disconnected render holds the same items", %{conn: conn} do
      body = conn |> get("/ui/list-stream") |> html_response(200)

      assert item_ids(body) == ["notes-1", "notes-2"]
      assert item_texts(body) == ["Milk", "Bread"]
    end
  end

  describe "stream operations" do
    test "insert appends, and the server keeps no list of the earlier items", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/list-stream")

      send(view.pid, {:insert, note(3, "Eggs"), []})
      html = render(view)

      assert item_ids(html) == ["notes-1", "notes-2", "notes-3"]
      assert item_texts(html) == ["Milk", "Bread", "Eggs"]

      # The page holds a, b and c, but the server's stream holds no items:
      # the client keeps them.
      assert %Phoenix.LiveView.LiveStream{inserts: [], deletes: []} = server_stream(view)
    end

    test "insert with at: 0 puts the new item first in DOM order (2.4.3)", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/list-stream")

      send(view.pid, {:insert, note(3, "Eggs"), [at: 0]})
      html = render(view)

      assert item_ids(html) == ["notes-3", "notes-1", "notes-2"]

      # Tab order follows DOM order: the select buttons come in that order.
      values =
        html
        |> list_node()
        |> Floki.find("button")
        |> Enum.flat_map(&Floki.attribute(&1, "value"))

      assert values == ["notes-3", "notes-1", "notes-2"]
      assert server_stream(view).inserts == []
    end

    test "delete removes the item and keeps the others", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/list-stream")
      send(view.pid, {:insert, note(3, "Eggs"), []})
      _ = render(view)

      send(view.pid, {:delete, note(2, "Bread")})
      html = render(view)

      refute has_element?(view, "#notes-2")
      assert has_element?(view, "#notes-1")
      assert has_element?(view, "#notes-3")
      assert item_ids(html) == ["notes-1", "notes-3"]
      assert server_stream(view).deletes == []
    end

    test "reset leaves only the new items", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/list-stream")

      send(view.pid, {:reset, [note(4, "Tea")]})
      html = render(view)

      assert item_ids(html) == ["notes-4"]
      assert item_texts(html) == ["Tea"]
      refute server_stream(view).reset?
    end

    test "inserting an existing item replaces its content in place and keeps its id",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/list-stream")

      send(view.pid, {:insert, note(1, "Oat milk"), []})
      html = render(view)

      assert item_ids(html) == ["notes-1", "notes-2"]
      assert item_texts(html) == ["Oat milk", "Bread"]
    end

    test "the rest of the tree is untouched by stream operations", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/list-stream")
      send(view.pid, {:insert, note(3, "Eggs"), []})
      send(view.pid, {:delete, note(1, "Milk")})

      assert has_element?(view, ~s(div#scroll[role="group"][aria-label="Notes"][tabindex="0"]))
      assert has_element?(view, "#title", "Notes")
    end
  end

  describe "select_item/3" do
    test "delivers on_select with the list id and the item id", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/list-stream")
      send(view.pid, {:observe, self()})

      assert %Phoenix.LiveViewTest.View{} = select_item(view, "notes", "notes-1")

      assert_receive {:lvn_event, "open",
                      %Event{
                        event: :on_select,
                        widget_id: "notes",
                        widget_type: "ListView",
                        value: "notes-1"
                      }}
    end

    test "works for an item inserted after mount", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/list-stream")
      send(view.pid, {:observe, self()})
      send(view.pid, {:insert, note(9, "Jam"), [at: 0]})

      select_item(view, "notes", "notes-9")

      assert_receive {:lvn_event, "open", %Event{value: "notes-9"}}
    end

    test "fails without sending for an unknown item, a missing list or a non-list",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/list-stream")
      send(view.pid, {:observe, self()})

      error = assert_raise ExUnit.AssertionError, fn -> select_item(view, "notes", "notes-7") end
      assert error.message =~ "has no item"

      error = assert_raise ExUnit.AssertionError, fn -> select_item(view, "nope", "notes-1") end
      assert error.message =~ "no widget has id"

      error = assert_raise ExUnit.AssertionError, fn -> select_item(view, "title", "notes-1") end
      assert error.message =~ "not a ListView"

      refute_received {:lvn_event, _, _}
    end

    test "raises ArgumentError for a non-string item id", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/list-stream")
      assert_raise ArgumentError, fn -> select_item(view, "notes", 1) end
    end

    @tag :capture_log
    test "a hand-built on_select message for a widget that is not a ListView is rejected",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/list-stream")
      send(view.pid, {:observe, self()})

      params = %{"lvn_widget" => "title", "lvn_event" => "on_select", "value" => "notes-1"}
      render_hook(view, "open", params)

      params = %{"lvn_widget" => "scroll", "lvn_event" => "on_select", "value" => "notes-1"}
      render_hook(view, "open", params)

      refute_received {:lvn_event, _, _}
    end
  end

  describe "tap/2" do
    test "presses a Button that is itself a static list item, whose id is on the <li>",
         %{conn: conn} do
      {:ok, view, html} = live(conn, "/ui/list-stream")
      send(view.pid, {:observe, self()})

      {:ok, doc} = Floki.parse_document(html)
      assert [{"li", _, [{"button", attrs, _}]}] = Floki.find(doc, "li#clear")
      refute List.keymember?(attrs, "id", 0)

      tap(view, "clear")

      assert_receive {:lvn_event, "clear", %Event{event: :on_press, widget_id: "clear"}}
    end
  end

  describe "accessibility" do
    test "assert_accessible/1 passes for the stream list view", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/list-stream")
      assert assert_accessible(view) == view
    end

    test "the list has role and name, and nothing is hidden (1.3.1, 4.1.2, 1.1.1)",
         %{conn: conn} do
      {:ok, _view, html} = live(conn, "/ui/list-stream")
      list = list_node(html)

      assert Floki.attribute(list, "role") == ["list"]
      assert Floki.attribute(list, "aria-label") == ["Notes"]
      refute html =~ "aria-hidden"
      refute html =~ "aria-selected"
    end
  end

  describe "errors" do
    test "a missing stream raises RenderError naming the list and what to add",
         %{conn: conn} do
      error = mount_error(conn, "/ui/list-stream/missing")

      assert %RenderError{errors: [%{reason: :unknown_stream, id: "notes"}]} = error
      assert error.message =~ ~s(ListView "notes")
      assert error.message =~ "call stream(socket, :notes, items) in mount/3"
    end

    test "an app without list_item/3 raises RenderError naming the list", %{conn: conn} do
      error = mount_error(conn, "/ui/list-stream/no-item")

      assert %RenderError{errors: [%{reason: :missing_list_item, id: "notes"}]} = error
      assert error.message =~ ~s(ListView "notes")
      assert error.message =~ "define list_item/3 in LiveViewNativeTest.UI.StreamNoListItemLive"
    end

    test "a list_item/3 result that is not a widget raises RenderError", %{conn: conn} do
      error = mount_error(conn, "/ui/list-stream/bad-item")

      assert %RenderError{errors: [%{reason: :invalid_list_item, id: "notes"}, inner]} = error
      assert inner.reason == :not_a_widget
      assert error.message =~ ~s(ListView "notes")
      assert error.message =~ ~s("notes-1")
    end

    test "a stream item with a Button bound to on_press raises :events_in_stream_item",
         %{conn: conn} do
      error = mount_error(conn, "/ui/list-stream/bad-item?kind=button")

      assert %RenderError{errors: [%{reason: :invalid_list_item}, inner]} = error
      assert %{reason: :events_in_stream_item, path: [], field: :events} = inner
    end

    test "a stream list in a ScreenHost screen raises :stream_in_screen", %{conn: conn} do
      error = mount_error(conn, "/ui/list-stream/screen")

      assert %RenderError{errors: [%{reason: :stream_in_screen, id: "notes"}]} = error
      assert error.message =~ "not supported in screens"
    end
  end

  test "list_item/3 is an optional callback detected at compile time" do
    assert StreamListLive.__lvn_ui_has_list_item__()
    refute LiveViewNativeTest.UI.StreamNoListItemLive.__lvn_ui_has_list_item__()
    refute LiveViewNativeTest.UI.CounterAppLive.__lvn_ui_has_list_item__()
    assert {:list_item, 3} in LiveViewNative.UI.App.behaviour_info(:optional_callbacks)
    assert %Widget{} = StreamListLive.list_item("notes", note(1, "A"), %{})
  end
end
