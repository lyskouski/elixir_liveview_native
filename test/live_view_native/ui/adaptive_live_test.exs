defmodule LiveViewNative.UI.AdaptiveLiveTest do
  # One adaptive screen in a real LiveView (docs/adr/R-093.md, D8 and D9):
  # the "lvn:environment" report, the re-render rule, the reporting element
  # and the accessibility of every layout. Not async: the LiveViews run
  # under the shared test endpoint.
  use ExUnit.Case, async: false
  use LiveViewNative.UI.Test

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias LiveViewNative.UI.{Environment, Event}
  alias LiveViewNativeTest.UI.AdaptiveAppLive

  @endpoint LiveViewNativeTest.Endpoint

  @markers ~w(layout-default layout-medium layout-expanded layout-expanded-pointer)

  setup do
    conn =
      build_conn()
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.put_req_header("accept", "text/html")

    {:ok, conn: conn}
  end

  defp doc(html) do
    {:ok, doc} = Floki.parse_document(html)
    doc
  end

  defp app_ids(html) do
    assert [app] = Floki.find(doc(html), "div.lvn-app")
    app |> Floki.find("[id]") |> Enum.flat_map(&Floki.attribute(&1, "id"))
  end

  defp marker(html), do: Enum.filter(app_ids(html), &(&1 in @markers))

  defp assigns(view), do: :sys.get_state(view.pid).socket.assigns

  defp observe(view) do
    send(view.pid, {:observe, self()})
    _ = render(view)
    flush_tree_calls()
  end

  defp flush_tree_calls do
    receive do
      {:widget_tree_called, _} -> flush_tree_calls()
    after
      0 -> :ok
    end
  end

  defp warnings(fun), do: ExUnit.CaptureLog.capture_log([level: :warning], fun)

  describe "the first render" do
    test "the disconnected render shows the compact layout", %{conn: conn} do
      body = conn |> get("/ui/adaptive") |> html_response(200)
      assert marker(body) == ["layout-default"]

      assert [adaptive] = Floki.find(doc(body), "#main.lvn-adaptive")
      assert Floki.attribute(adaptive, "data-lvn-width") == ["compact"]
      assert Floki.attribute(adaptive, "data-lvn-input") == ["touch"]
    end

    test "the reporting element is a hidden, empty sibling right after .lvn-app", %{conn: conn} do
      body = conn |> get("/ui/adaptive") |> html_response(200)

      assert [{"div", attrs, []}] =
               Floki.find(
                 doc(body),
                 ~s(div.lvn-app + #lvn-environment[phx-hook="LvnEnvironment"])
               )

      assert {"hidden", "hidden"} in attrs or {"hidden", ""} in attrs
      assert Floki.find(doc(body), "div.lvn-app #lvn-environment") == []
      refute Enum.any?(attrs, fn {name, _} -> name in ["role", "tabindex"] end)
      refute Enum.any?(attrs, fn {name, _} -> String.starts_with?(name, "aria-") end)
    end

    test ":lvn_environment is assigned on mount, and the connected render is compact",
         %{conn: conn} do
      {:ok, view, html} = live(conn, "/ui/adaptive")
      assert assigns(view).lvn_environment == Environment.default()
      assert marker(html) == ["layout-default"]
    end
  end

  describe "set_environment/2" do
    test "switches to the expanded pointer layout and back to the compact one", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/adaptive")

      set_environment(view, width: 1280, input: :pointer)
      assert marker(render(view)) == ["layout-expanded-pointer"]
      assert find(view, "hint")

      assert %Environment{width: 1280, width_class: :expanded, input: :pointer} =
               assigns(view).lvn_environment

      set_environment(view, width: 800, input: :touch)
      assert marker(render(view)) == ["layout-medium"]

      set_environment(view, width: 360, input: :touch)
      assert marker(render(view)) == ["layout-default"]
      refute find(view, "hint")
    end

    test "width 320 is the compact layout (1.4.10)", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/adaptive")
      set_environment(view, width: 1280, input: :pointer)
      set_environment(view, width: 320, input: :touch)
      assert marker(render(view)) == ["layout-default"]
    end

    test "a tablet at 800 x 1280 and at 1280 x 800 picks by width alone (1.3.4)",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/adaptive")

      set_environment(view, width: 800, input: :touch)
      assert marker(render(view)) == ["layout-medium"]
      assert_accessible(view)

      set_environment(view, width: 1280, input: :touch)
      assert marker(render(view)) == ["layout-expanded"]
      assert_accessible(view)
    end

    test "rejects anything but exactly width: and input:", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/adaptive")

      for bad <- [
            [width: 360],
            [input: :touch],
            [width: -1, input: :touch],
            [width: "360", input: :touch],
            [width: 360, input: :mouse],
            [width: 360, input: :touch, insets: %{}],
            :bad
          ] do
        assert_raise ArgumentError, ~r/set_environment\/2/, fn -> set_environment(view, bad) end
      end
    end
  end

  describe "the lvn:environment event" do
    test "the same width class and input twice does not re-render", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/adaptive")
      observe(view)

      set_environment(view, width: 1280, input: :pointer)
      _ = assigns(view)
      assert_received {:widget_tree_called, :expanded}
      flush_tree_calls()

      set_environment(view, width: 1440, input: :pointer)
      _ = assigns(view)
      refute_received {:widget_tree_called, _}

      # The stored width is the one of the last change of class or input.
      assert assigns(view).lvn_environment.width == 1280

      set_environment(view, width: 1440, input: :touch)
      _ = assigns(view)
      assert_received {:widget_tree_called, :expanded}
    end

    test "an invalid payload is ignored and the log has none of its values", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/adaptive")
      set_environment(view, width: 1280, input: :pointer)

      for payload <- [
            %{"width" => -5, "input" => "pointer"},
            %{"width" => 360, "input" => "pen"},
            %{"width" => [4, 5], "input" => "touch"},
            %{"input" => "touch"}
          ] do
        log = warnings(fn -> render_hook(view, "lvn:environment", payload) end)

        assert log =~ "ignored an lvn:environment event"
        refute log =~ "-5"
        refute log =~ "pen"
        refute log =~ "[4, 5]"
        assert marker(render(view)) == ["layout-expanded-pointer"]
        assert Process.alive?(view.pid)
      end
    end

    test "the app's own handle_event/3 never receives lvn:environment", %{conn: conn} do
      # The fixture has no handle_event/3 clause for it, so reaching the app
      # would crash the LiveView.
      {:ok, view, _html} = live(conn, "/ui/adaptive")
      render_hook(view, "lvn:environment", %{"width" => 900, "input" => "touch"})
      assert Process.alive?(view.pid)
      assert marker(render(view)) == ["layout-expanded"]
    end
  end

  describe "accessibility at phone, tablet and desktop sizes" do
    @sizes [
      {360, :touch, "layout-default", ~w(layout-default title notes note-1 note-2 save)},
      {800, :touch, "layout-medium", ~w(layout-medium title notes note-1 note-2 detail save)},
      {1280, :touch, "layout-expanded", ~w(notes note-1 note-2 layout-expanded detail save)},
      {1280, :pointer, "layout-expanded-pointer",
       ~w(notes note-1 note-2 layout-expanded-pointer detail hint save)}
    ]

    test "every layout passes assert_accessible/1, with ids in tree order (2.1.1, 2.4.3)",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/adaptive")

      for {width, input, marker, order} <- @sizes do
        set_environment(view, width: width, input: input)
        html = render(view)

        assert marker(html) == [marker]
        # The wrapper's own id (the app has a keymap) comes first.
        assert app_ids(html) == ["lvn-app", "safe", "main" | order], marker
        assert accessibility_problems(view) == [], marker
        assert_accessible(view)
      end
    end

    test "the wrappers are :generic and the Save button keeps its role and name (4.1.2)",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/adaptive")

      for {width, input, _marker, _order} <- @sizes do
        set_environment(view, width: width, input: input)
        assert_widget(view, id: "safe", role: :generic, name: nil)
        assert_widget(view, id: "main", role: :generic, name: nil)
        assert_widget(view, id: "save", role: :button, name: "Save", state: [disabled: false])
        assert_widget(view, id: "notes", role: :list, name: "Notes")
      end
    end

    test "tap/2 and the Save hotkey reach handle_event/3 at every size (2.1.1, 2.1.4)",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/adaptive")
      observe(view)

      for {width, input, marker, _order} <- @sizes do
        set_environment(view, width: width, input: input)

        tap(view, "save")
        assert_receive {:lvn_event, "save", %Event{event: :on_press, widget_id: "save"}}

        render_hook(view, "save", %{
          "lvn_widget" => "save",
          "lvn_event" => "on_press",
          "lvn_hotkey" => "Control+S"
        })

        assert_receive {:lvn_event, "save", %Event{event: :on_press, widget_id: "save"}},
                       100,
                       marker

        assert [_one] = Floki.find(doc(render(view)), ~s([aria-keyshortcuts="Control+S"]))
      end
    end

    test "the reporting element and the wrappers add no tab stop (2.4.3, 2.4.7)", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/ui/adaptive")
      set_environment(view, width: 1280, input: :pointer)
      html = render(view)

      for selector <- [
            "#lvn-environment",
            ".lvn-safe-area",
            ".lvn-adaptive",
            ".lvn-adaptive-layout"
          ] do
        for {_tag, attrs, _} <- Floki.find(doc(html), selector), {name, _} <- attrs do
          refute name in ["tabindex", "role", "style"], "#{selector} #{name}"
          refute String.starts_with?(name, "aria-"), "#{selector} #{name}"
        end
      end
    end

    test "the layout of AdaptiveAppLive matches the pure TestRenderer at each size" do
      for {width, input, marker, _order} <- @sizes do
        {:ok, env} = Environment.new(width: width, input: input)

        {:ok, state} =
          LiveViewNative.UI.TestRenderer.render(AdaptiveAppLive.tree(),
            defs: LiveViewNative.UI.Widgets.core(),
            environment: env
          )

        assert find(state, marker)
      end
    end
  end
end
