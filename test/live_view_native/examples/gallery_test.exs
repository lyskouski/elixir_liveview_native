defmodule LiveViewNative.Examples.GalleryTest do
  # Tests the LiveView and screens of examples/gallery (R-037,
  # docs/adr/R-037.md). Only `examples/gallery/lib/gallery_web/live` is
  # compiled into the library's test build; `GalleryWeb.GalleryLive` is
  # served by the shared test endpoint at /gallery and /gallery/:screen.
  # This is the suite CI runs; the example's own suite adds the endpoint,
  # router and layout checks.
  use ExUnit.Case, async: true
  use LiveViewNative.UI.Test

  import ExUnit.CaptureLog
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest, except: [submit_form: 2]

  alias GalleryWeb.Catalog
  alias LiveViewNative.UI.{App, ScreenHost, ScreenManager, Widget, Widgets}
  alias LiveViewNative.UI.Action.{Hotkey, Keymap}

  doctest GalleryWeb.Catalog
  doctest GalleryWeb.WidgetScreen
  doctest GalleryWeb.Screens.Form

  @endpoint LiveViewNativeTest.Endpoint
  @base "/gallery"
  @lib Path.expand("../../../examples/gallery/lib", __DIR__)
  @priv Path.expand("../../../examples/gallery/priv", __DIR__)

  setup do
    conn =
      build_conn()
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.put_req_header("accept", "text/html")

    {:ok, conn: conn}
  end

  # Helpers

  defp path(name), do: "#{@base}/#{name}"

  defp mount_view(conn, path \\ @base) do
    {:ok, view, _html} = live(conn, path)
    view
  end

  defp assigns(view), do: :sys.get_state(view.pid).socket.assigns
  defp manager(view), do: ScreenHost.manager(assigns(view))
  defp screen_name(view), do: ScreenManager.current(manager(view)).name

  defp tree(view), do: App.__tree__(GalleryWeb.GalleryLive, assigns(view))

  defp types(%Widget{type: type, children: children}),
    do: [type | Enum.flat_map(children, &types/1)]

  defp types(_text), do: []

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

  defp announced(view) do
    assert [node] = view |> render() |> app_node() |> Floki.find("#lvn-announcer")
    node |> Floki.text() |> String.trim()
  end

  defp text_of(view, id) do
    %Widget{children: [text]} = find(view, id)
    text
  end

  defp button(view, id) do
    assert [{"button", attrs, _} = node] = view |> render() |> app_node() |> Floki.find("##{id}")
    {attrs, node}
  end

  # The handler each hotkey button sends, as the LvnHotkeys hook does.
  @handlers %{"back" => "back", "demo-button" => "demo"}

  defp press(view, widget, hotkey) do
    params = %{"lvn_widget" => widget, "lvn_event" => "on_press", "lvn_hotkey" => hotkey}
    render_hook(view, Map.fetch!(@handlers, widget), params)
    view
  end

  defp title_of(conn, path) do
    body =
      conn
      |> Phoenix.Controller.put_root_layout(html: {LiveViewNativeTest.UI.Layouts, :root})
      |> get(path)
      |> html_response(200)

    assert [title] = body |> Floki.parse_document!() |> Floki.find("title")
    title |> Floki.text() |> String.trim()
  end

  # Runs `fun`, which returns a view, and returns it with the warning lines
  # logged meanwhile by this test's own processes (the test process, which
  # does the static render, and the LiveView). Other async tests log at the
  # same time, so their lines are left out.
  defp own_warnings(fun) do
    {view, log} =
      with_log([level: :warning, format: "$metadata$message\n", metadata: [:pid]], fun)

    own =
      log
      |> String.split("\n", trim: true)
      |> Enum.filter(&String.contains?(&1, [pid_text(self()), pid_text(view.pid)]))

    {view, own}
  end

  # A pid as the log metadata prints it, for example "<0.123.0>".
  defp pid_text(pid), do: pid |> :erlang.pid_to_list() |> List.to_string()

  defp lib_files, do: Path.wildcard(Path.join(@lib, "**/*.ex"))

  # Every check that needs only one rendered page, used for every screen.
  defp assert_page(view, title) do
    html = render(view)
    app = app_node(html)

    assert [_main] = Floki.find(app, "main"), "#{title}: one main landmark"
    assert [_header] = Floki.find(app, "header"), "#{title}: one banner"
    assert Floki.find(app, "main header") == [], "#{title}: the banner is outside main"
    assert [h1] = Floki.find(app, "h1"), "#{title}: one level 1 heading"
    assert h1 |> Floki.text() |> String.trim() == title

    # DOM order: AppBar, then the body, then the bottom bar and the FAB.
    body = Floki.raw_html(app)
    {header_at, _} = :binary.match(body, "<header")
    {main_at, _} = :binary.match(body, "<main")
    assert header_at < main_at, "#{title}: AppBar before body"

    for marker <- [~s(class="lvn-bottom-nav"), ~s(class="lvn-scaffold__fab")] do
      case :binary.match(body, marker) do
        {at, _} -> assert main_at < at, "#{title}: #{marker} after body"
        :nomatch -> :ok
      end
    end

    # No style of the gallery's own: only the CSS custom properties the
    # widgets themselves write.
    for node <- Floki.find(app, "[style]"),
        declaration <- node |> attr("style") |> String.split(";", trim: true) do
      assert String.starts_with?(String.trim(declaration), "--lvn-"),
             "#{title}: inline style #{inspect(declaration)}"
    end

    view
  end

  describe "catalog" do
    test "has exactly one entry per core widget" do
      core_types = Enum.map(Widgets.core(), & &1.__widget_def__().type)
      titles = Enum.map(Catalog.entries(), & &1.title)

      assert length(Catalog.entries()) == 64
      assert Enum.sort(titles) == Enum.sort(core_types)
      assert Enum.sort(Enum.map(Catalog.entries(), & &1.module)) == Enum.sort(Widgets.core())
      assert Enum.uniq(titles) == titles

      names = Enum.map(Catalog.entries(), & &1.name)
      assert Enum.uniq(names) == names

      for entry <- Catalog.entries() do
        assert entry.title == entry.module.__widget_def__().type
        assert entry.group in Catalog.groups()
        assert Atom.to_string(entry.name) =~ ~r/\A[a-z][a-z0-9_]*\z/
        assert Macro.underscore(entry.title) == Atom.to_string(entry.name)
        assert is_binary(entry.description) and entry.description != ""
        refute entry.description =~ "\n"
      end
    end

    test "lists the entries group by group, in the order of the groups" do
      order = Catalog.entries() |> Enum.map(& &1.group) |> Enum.dedup()
      assert order == Catalog.groups()
    end

    test "the host's screens are the index followed by one screen per entry, in order",
         %{conn: conn} do
      view = mount_view(conn)
      assert manager(view).order == [:index | Enum.map(Catalog.entries(), & &1.name)]
    end
  end

  describe "every screen" do
    test "mounts without a warning and shows its widget, accessibly", %{conn: conn} do
      for entry <- Catalog.entries() do
        {view, own} = own_warnings(fn -> mount_view(conn, path(entry.name)) end)
        assert own == [], "#{entry.title}: #{Enum.join(own, "\n")}"
        assert screen_name(view) == entry.name
        assert entry.title in types(tree(view)), "#{entry.title} is not in its screen"

        view
        |> assert_accessible()
        |> assert_page(entry.title)
      end
    end

    test "the index renders and is accessible", %{conn: conn} do
      conn |> mount_view() |> assert_accessible() |> assert_page("Widget gallery")
    end

    test "every screen has Back with the Alt+Shift+ArrowLeft hotkey (2.1.4)", %{conn: conn} do
      for entry <- Catalog.entries() do
        view = mount_view(conn, path(entry.name))
        {attrs, node} = button(view, "back")
        assert {"aria-keyshortcuts", "Alt+Shift+ArrowLeft"} in attrs, entry.title
        assert [{"kbd", kbd_attrs, _}] = Floki.find(node, "kbd.lvn-hotkey")
        assert {"aria-hidden", "true"} in kbd_attrs
      end
    end

    test "the page title is the screen's title (2.4.2)", %{conn: conn} do
      assert title_of(conn, @base) == "Widget gallery"

      for entry <- Catalog.entries() do
        assert title_of(conn, path(entry.name)) == entry.title
      end
    end

    test "every Image and Avatar has a text alternative or is decorative (1.1.1)",
         %{conn: conn} do
      for entry <- Catalog.entries() do
        view = mount_view(conn, path(entry.name))

        for {"img", attrs, _} <- view |> render() |> app_node() |> Floki.find("img") do
          assert List.keymember?(attrs, "alt", 0), "#{entry.title}: img without alt"
        end
      end
    end
  end

  describe "navigation" do
    test "every tile opens its screen, and Back returns focus to the tile (2.4.3, 4.1.3)",
         %{conn: conn} do
      view = mount_view(conn)
      assert announced(view) == ""

      for entry <- Catalog.entries() do
        tile = Catalog.tile_id(entry)
        before = nav(view)

        tap(view, tile)
        assert screen_name(view) == entry.name
        assert_patch(view, path(entry.name))
        assert nav(view) == before + 1
        assert screen_attr(view, "data-lvn-focus") == nil
        assert announced(view) == entry.title

        tap(view, "back")
        assert screen_name(view) == :index
        assert_patch(view, @base)
        assert screen_attr(view, "data-lvn-focus") == tile
        assert announced(view) == "Widget gallery"
        assert ScreenManager.history(manager(view)) == []
      end
    end

    test "Back on a deep-linked screen switches to the index", %{conn: conn} do
      view = mount_view(conn, path(:slider))
      assert ScreenManager.history(manager(view)) == []

      tap(view, "back")
      assert screen_name(view) == :index
      assert_patch(view, @base)
      assert announced(view) == "Widget gallery"

      # From the index, Back pops again.
      view |> tap("open-slider") |> tap("back")
      assert screen_attr(view, "data-lvn-focus") == "open-slider"
    end

    test "every index tile is a native button named by its widget type (2.4.4, 4.1.2)",
         %{conn: conn} do
      view = mount_view(conn)
      html = render(view)

      for entry <- Catalog.entries() do
        id = Catalog.tile_id(entry)
        assert_widget(view, id: id, role: :button, name: entry.title)
        assert [{"button", _attrs, _}] = html |> app_node() |> Floki.find("##{id}")
      end

      names = Enum.map(Catalog.entries(), & &1.title)
      assert length(Enum.uniq(names)) == 64

      for group <- Catalog.groups() do
        assert html |> app_node() |> Floki.find(~s([role="group"][aria-label="#{group}"])) != []
      end
    end
  end

  describe "overlays" do
    test "Dialog opens, is accessible while open, and closes by an action or dismiss",
         %{conn: conn} do
      view = conn |> mount_view(path(:dialog)) |> tap("open-dialog")
      assert find(view, "discard").props.open
      view |> assert_accessible() |> assert_page("Dialog")

      respond(view, "discard", "discard")
      refute find(view, "discard").props.open
      assert text_of(view, "dialog-answer") == "Last answer: discard"

      view |> tap("open-dialog") |> dismiss("discard")
      refute find(view, "discard").props.open
      assert text_of(view, "dialog-answer") == "Last answer: dismissed"
    end

    test "DialogAction refuses its disabled action", %{conn: conn} do
      view = conn |> mount_view(path(:dialog_action)) |> tap("open-plans") |> assert_accessible()

      assert_raise ExUnit.AssertionError, ~r/disabled/, fn -> respond(view, "plans", "team") end

      respond(view, "plans", "pro")
      assert text_of(view, "plan-value") == "Plan: pro"
    end

    test "BottomSheet opens, is accessible while open, and closes by dismiss or its button",
         %{conn: conn} do
      view = conn |> mount_view(path(:bottom_sheet)) |> tap("open-sheet")
      assert find(view, "share-sheet").props.open
      view |> assert_accessible() |> assert_page("BottomSheet")

      dismiss(view, "share-sheet")
      refute find(view, "share-sheet").props.open

      view |> tap("open-sheet") |> tap("copy-link")
      refute find(view, "share-sheet").props.open
      assert text_of(view, "copied") == "Link copied: yes"
    end

    test "Snackbar is shown in its status region without moving focus (4.1.3)",
         %{conn: conn} do
      view = mount_view(conn, path(:snackbar))
      before_nav = nav(view)
      before_focus = screen_attr(view, "data-lvn-focus")

      tap(view, "show-message")
      assert find(view, "sent").props.open
      view |> assert_accessible() |> assert_page("Snackbar")

      assert [region] = view |> render() |> app_node() |> Floki.find("#sent")
      assert attr(region, "role") == "status"
      assert Floki.text(region) =~ "Message sent"
      assert nav(view) == before_nav
      assert screen_attr(view, "data-lvn-focus") == before_focus

      dismiss(view, "sent")
      refute find(view, "sent").props.open
    end

    test "Drawer opens from the menu button and closes on a choice", %{conn: conn} do
      view = conn |> mount_view(path(:drawer)) |> tap("menu")
      assert find(view, "drawer").props.open
      view |> assert_accessible() |> assert_page("Drawer")

      select_item(view, "drawer", "sent")
      refute find(view, "drawer").props.open
      assert text_of(view, "page-value") == "Current page: Sent"
    end
  end

  describe "sizes" do
    test "Adaptive shows the compact layout by default and the expanded one on a wide screen",
         %{conn: conn} do
      view = mount_view(conn, path(:adaptive))
      assert find(view, "compact-text")
      refute find(view, "expanded-text")

      set_environment(view, width: 1200, input: :pointer)
      refute find(view, "compact-text")
      assert find(view, "expanded-text")
      view |> assert_accessible() |> assert_page("Adaptive")
    end

    test "AdaptiveLayout chooses the pointer layout for a pointer", %{conn: conn} do
      view = mount_view(conn, path(:adaptive_layout))
      assert find(view, "touch-hint")

      set_environment(view, width: 360, input: :pointer)
      assert find(view, "pointer-hint")
      refute find(view, "touch-hint")
    end
  end

  describe "inputs" do
    test "TextField", %{conn: conn} do
      view = mount_view(conn, path(:text_field))
      assert text_of(view, "greeting") == "Hello, stranger"
      enter_text(view, "name", "Ada")
      assert text_of(view, "greeting") == "Hello, Ada"
    end

    test "Checkbox and Switch", %{conn: conn} do
      view = mount_view(conn, path(:checkbox))
      assert text_of(view, "subscribed") == "Subscribed: no"
      toggle(view, "subscribe")
      assert text_of(view, "subscribed") == "Subscribed: yes"

      view = mount_view(conn, path(:switch))
      assert text_of(view, "notifications-state") == "Notifications: off"
      toggle(view, "notifications")
      assert text_of(view, "notifications-state") == "Notifications: on"
    end

    test "Radio", %{conn: conn} do
      view = mount_view(conn, path(:radio))
      assert text_of(view, "delivery") == "Delivery: Standard"
      toggle(view, "delivery-express")
      assert text_of(view, "delivery") == "Delivery: Express"
    end

    test "Slider", %{conn: conn} do
      view = mount_view(conn, path(:slider))
      assert text_of(view, "volume-value") == "Volume: 40"
      set_value(view, "volume", 70)
      assert text_of(view, "volume-value") == "Volume: 70"
    end

    test "Dropdown and DropdownItem", %{conn: conn} do
      view = mount_view(conn, path(:dropdown))
      assert text_of(view, "country-value") == "Country: none"
      set_value(view, "country", "fr")
      assert text_of(view, "country-value") == "Country: France"

      view = mount_view(conn, path(:dropdown_item))
      assert text_of(view, "size-value") == "Size: Medium"
      set_value(view, "size", "l")
      assert text_of(view, "size-value") == "Size: Large"
    end

    test "DatePicker", %{conn: conn} do
      view = mount_view(conn, path(:date_picker))
      assert text_of(view, "delivery-day-value") == "Delivery day: not chosen"
      enter_text(view, "delivery-day", "2027-05-01")
      assert text_of(view, "delivery-day-value") == "Delivery day: 2027-05-01"
    end

    test "Form blocks an invalid submit and accepts a valid one", %{conn: conn} do
      view = mount_view(conn, path(:form))

      submit_form(view, "signup")
      assert text_of(view, "signup-result") == "No account yet"
      assert find(view, "email").props.error == "must contain @"
      assert_accessible(view)

      view |> enter_text("email", "ada@example.com") |> submit_form("signup")
      assert text_of(view, "signup-result") == "Account created for ada@example.com"
    end
  end

  describe "gestures" do
    test "every gesture updates the last gesture text (2.5.1)", %{conn: conn} do
      view = mount_view(conn, path(:gesture_detector))
      assert text_of(view, "last-gesture") == "Last gesture: none"

      tap(view, "photo")
      assert text_of(view, "last-gesture") == "Last gesture: tap"
      double_tap(view, "photo")
      assert text_of(view, "last-gesture") == "Last gesture: double tap"
      long_press(view, "photo")
      assert text_of(view, "last-gesture") == "Last gesture: long press"

      for direction <- [:left, :right, :up, :down] do
        swipe(view, "photo", direction)
        assert text_of(view, "last-gesture") == "Last gesture: swipe #{direction}"
      end
    end

    test "every gesture but tap has a visible button that sends the same event", %{conn: conn} do
      view = mount_view(conn, path(:gesture_detector))
      app = view |> render() |> app_node()

      for event <-
            ~w(on_double_tap on_long_press on_swipe_left on_swipe_right on_swipe_up on_swipe_down) do
        assert [button] = Floki.find(app, ~s(button[data-lvn-gesture="#{event}"]))
        assert attr(button, "phx-click") == "gesture"
        assert attr(button, "phx-value-lvn_event") == event
        assert button |> Floki.text() |> String.trim() != ""
      end
    end
  end

  describe "hotkeys" do
    test "Alt+Shift+ArrowLeft goes back to the tile that opened the screen", %{conn: conn} do
      view = conn |> mount_view() |> tap("open-chip")
      press(view, "back", "Alt+Shift+ArrowLeft")
      assert screen_name(view) == :index
      assert screen_attr(view, "data-lvn-focus") == "open-chip"
    end

    test "the Button screen binds Alt+Shift+D and shows it", %{conn: conn} do
      view = mount_view(conn, path(:button))
      {attrs, node} = button(view, "demo-button")
      assert {"aria-keyshortcuts", "Alt+Shift+D"} in attrs
      assert [_] = Floki.find(node, "kbd.lvn-hotkey")

      press(view, "demo-button", "Alt+Shift+D")
      assert text_of(view, "demo-count") == "Demo action ran 1 times"
    end

    test "a remapped hotkey is shown and works, and the old one is stale", %{conn: conn} do
      view = conn |> mount_view() |> tap("open-slider")
      send(view.pid, {:remap_hotkey, :back, "Alt+Shift+B"})

      {attrs, node} = button(view, "back")
      assert {"aria-keyshortcuts", "Alt+Shift+B"} in attrs
      assert [_] = Floki.find(node, "kbd.lvn-hotkey")

      # Also proves that `own_warnings/1` sees a warning of the LiveView.
      {view, own} = own_warnings(fn -> press(view, "back", "Alt+Shift+ArrowLeft") end)
      assert [line] = own
      assert line =~ ":stale_hotkey"
      assert screen_name(view) == :slider

      press(view, "back", "Alt+Shift+B")
      assert screen_name(view) == :index
    end

    test "an invalid remap keeps the old hotkey", %{conn: conn} do
      view = conn |> mount_view() |> tap("open-slider")

      log =
        capture_log([level: :warning], fn ->
          send(view.pid, {:remap_hotkey, :back, "Tab"})
          render(view)
        end)

      assert log =~ "Gallery keymap not changed"
      {attrs, _} = button(view, "back")
      assert {"aria-keyshortcuts", "Alt+Shift+ArrowLeft"} in attrs
    end

    test "a hotkey can be turned off", %{conn: conn} do
      view = conn |> mount_view() |> tap("open-slider")
      send(view.pid, {:disable_hotkey, :back})

      {attrs, node} = button(view, "back")
      refute List.keymember?(attrs, "aria-keyshortcuts", 0)
      assert Floki.find(node, "kbd.lvn-hotkey") == []
    end

    test "every hotkey has modifiers and is not a single character" do
      keymap = GalleryWeb.GalleryLive.default_keymap()
      ids = keymap |> Keymap.actions() |> Enum.map(& &1.id)
      assert Enum.sort(ids) == [:back, :demo]

      for id <- ids do
        hotkey = Keymap.hotkey(keymap, id, :web)
        assert length(hotkey.modifiers) >= 2
        refute Hotkey.single_character?(hotkey)
      end
    end
  end

  describe "single code base" do
    test "no code for one platform in the example's lib" do
      files = lib_files()
      assert length(files) > 64

      for file <- files,
          {line, number} <- Enum.with_index(String.split(File.read!(file), "\n"), 1) do
        refute line =~ ~r/Target|platform|:web\b|:ios|:android|:desktop|:macos|:windows|:linux/,
               "#{file}:#{number}: #{line}"
      end
    end

    test "no CSS of its own, and a viewport that allows zoom (1.4.4)" do
      assert Path.wildcard(Path.join(@priv, "**/*.css")) == []

      layout = File.read!(Path.join(@lib, "gallery_web/layouts.ex"))
      [template] = Regex.run(~r/~H""".*?"""/s, layout)
      assert [viewport] = Regex.run(~r/<meta name="viewport"[^>]*>/, template)
      assert viewport =~ ~s(content="width=device-width, initial-scale=1, viewport-fit=cover")
      refute viewport =~ "maximum-scale"
      refute viewport =~ "user-scalable"
      refute template =~ "<main"
    end

    test "no screen sets a duration of its own, and the stylesheet reduces motion (2.3.3)",
         %{conn: conn} do
      for name <- [:animated_container, :animated_opacity, :animated_switcher] do
        view = mount_view(conn, path(name))

        for %Widget{props: props} <- [
              find(view, "growing-box"),
              find(view, "fading-hint"),
              find(view, "status")
            ],
            not is_nil(props) do
          assert props[:duration] in [nil, LiveViewNative.UI.Animation.default_duration()]
        end
      end

      for file <- lib_files() do
        refute File.read!(file) =~ ~r/duration:\s*\d/, file
      end

      css = File.read!(Path.expand("../../../priv/static/live_view_native_ui.css", __DIR__))
      assert css =~ "prefers-reduced-motion: reduce"
    end

    test "color is never the only signal: badges, chips and progress have text (1.4.1)",
         %{conn: conn} do
      view = mount_view(conn, path(:badge))
      assert text_of(view, "unread") == "Unread messages: 3"

      view = mount_view(conn, path(:chip))
      assert text_of(view, "chip-state") == "Filter Elixir: on"
      tap(view, "elixir")
      assert text_of(view, "chip-state") == "Filter Elixir: off"

      view = mount_view(conn, path(:linear_progress))
      assert find(view, "upload").props.value_text == "40 %"
      tap(view, "advance")
      assert find(view, "upload").props.value_text == "60 %"
    end
  end
end
